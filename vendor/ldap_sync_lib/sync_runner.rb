# encoding: utf-8
require 'fileutils'
require 'securerandom'

module LdapSync
  # Runs the sync rake task in a separate OS process.
  #
  # The sync must not run inside the web server process: it sets process-wide
  # flags (AuthSourceLdap.running_rake) and a dry run permanently patches the
  # User and Group classes so that nothing gets saved. In a child process both
  # are harmless and disappear when the process exits.
  #
  # Each run writes its output to tmp/ldap_sync/run-<id>.log. The rake task
  # holds tmp/ldap_sync/sync.lock while it runs, so only one sync (button,
  # cron or manual rake call) can run at a time.
  module SyncRunner
    TASK      = 'redmine:plugins:ldap_sync:sync_all'.freeze
    TIMEOUT   = 3600 # seconds
    KEEP_RUNS = 10
    MAX_OUTPUT = 200 * 1024 # bytes returned to the browser
    ID_FORMAT = /\A\h{16}\z/

    module_function

    def dir
      Rails.root.join('tmp', 'ldap_sync')
    end

    def lock_path
      dir.join('sync.lock')
    end

    # Takes the sync lock for the lifetime of the current process (used by the
    # rake task). Returns false if another sync holds it.
    def acquire_lock!
      FileUtils.mkdir_p(dir)
      @lock_file ||= File.open(lock_path, File::RDONLY | File::CREAT, 0644)
      @lock_file.flock(File::LOCK_EX | File::LOCK_NB) ? true : false
    end

    # true while any sync holds the lock
    def running?
      FileUtils.mkdir_p(dir)
      File.open(lock_path, File::RDONLY | File::CREAT, 0644) do |f|
        locked = f.flock(File::LOCK_EX | File::LOCK_NB)
        f.flock(File::LOCK_UN) if locked
        !locked
      end
    end

    # Starts the sync in the background and returns the run id.
    def start(dry_run:)
      FileUtils.mkdir_p(dir)
      cleanup

      id  = SecureRandom.hex(8)
      log = log_path(id)
      File.write(log, "#{dry_run ? 'Dry run' : 'Sync'} started at #{Time.current}\n\n")

      env = {
        'RAILS_ENV' => Rails.env.to_s,
        'LOG_LEVEL' => 'change',
        # the rake task only checks whether DRY_RUN is set, so unset it (nil)
        # for a real run instead of passing '0'
        'DRY_RUN'   => (dry_run ? '1' : nil)
      }
      pid = Process.spawn(env, Gem.ruby, Rails.root.join('bin', 'rails').to_s, TASK,
                          :chdir => Rails.root.to_s,
                          :in    => File::NULL,
                          :out   => [log.to_s, 'a'],
                          :err   => [:child, :out],
                          :pgroup => true)
      File.write(pid_path(id), pid.to_s)
      watch(id, pid)
      id
    end

    # { state: 'running' | 'succeeded' | 'failed' | 'unknown', output: '...' }
    # or nil if the run does not exist
    def status(id)
      raise ArgumentError, 'invalid run id' unless id.to_s.match?(ID_FORMAT)
      return nil unless File.exist?(log_path(id))

      state =
        if File.exist?(exit_path(id))
          File.read(exit_path(id)).strip == '0' ? 'succeeded' : 'failed'
        elsif alive?(File.read(pid_path(id)).to_i)
          'running'
        else
          # the web worker that started the run was restarted before the
          # process ended, so the exit code was not recorded
          'unknown'
        end

      { :state => state, :output => tail(log_path(id)) }
    end

    # Reaps the child, enforces the timeout and records the exit code.
    def watch(id, pid)
      Thread.new do
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + TIMEOUT
        status = nil
        loop do
          _, status = Process.wait2(pid, Process::WNOHANG)
          break if status

          if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
            Process.kill('TERM', -pid) rescue nil
            File.open(log_path(id), 'a') { |f| f.puts "\nTimed out after #{TIMEOUT / 60} minutes, process terminated." }
            _, status = Process.wait2(pid)
            break
          end
          sleep 1
        end
        File.write(exit_path(id), (status.exitstatus || 'killed').to_s)
      rescue => e
        Rails.logger.error "LdapSync::SyncRunner watcher for run #{id} failed: #{e.message}"
      end
    end

    def alive?(pid)
      return false unless pid > 0
      Process.kill(0, pid)
      true
    rescue Errno::ESRCH
      false
    rescue Errno::EPERM
      true
    end

    def tail(path)
      size = File.size(path)
      File.open(path, 'rb') do |f|
        f.seek([size - MAX_OUTPUT, 0].max)
        f.read.force_encoding('UTF-8').scrub
      end
    end

    # keeps the files of the last KEEP_RUNS runs
    def cleanup
      logs = Dir[dir.join('run-*.log').to_s].sort_by { |f| File.mtime(f) }
      logs[0...[logs.size - KEEP_RUNS, 0].max].each do |log|
        id = File.basename(log, '.log').delete_prefix('run-')
        [log, pid_path(id), exit_path(id)].each { |f| FileUtils.rm_f(f) }
      end
    end

    def log_path(id);  dir.join("run-#{id}.log");  end
    def pid_path(id);  dir.join("run-#{id}.pid");  end
    def exit_path(id); dir.join("run-#{id}.exit"); end
  end
end
