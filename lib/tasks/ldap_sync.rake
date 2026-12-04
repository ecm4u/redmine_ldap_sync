# encoding: utf-8
namespace :redmine do
  namespace :plugins do
    namespace :ldap_sync do

      desc "Synchronize redmine's users fields and groups with those on LDAP"
      task :sync_users => :environment do |t, args|
        ensure_infectors_loaded
        init_task

        AuthSourceLdap.activate_users! unless ENV['ACTIVATE_USERS'].nil?
        AuthSourceLdap.all.each do |as|
          trace "Synchronizing '#{as.name}' users..."
          as.sync_users
        end
      end

      desc "Synchronize redmine's groups fields with those on LDAP"
      task :sync_groups => :environment do |t, args|
        ensure_infectors_loaded
        init_task

        AuthSourceLdap.all.each do |as|
          trace "Synchronizing '#{as.name}' groups..."
          as.sync_groups
        end
      end

      desc "Synchronize both redmine's users and groups with LDAP"
      task :sync_all => [:sync_groups, :sync_users]

      def ensure_infectors_loaded
        # to_prepare nem fut rake task-nál, ezért itt töltjük be az infectorokat
        vendor_lib = File.expand_path('../../vendor/ldap_sync_lib', File.dirname(__FILE__))
        $LOAD_PATH.unshift(vendor_lib) unless $LOAD_PATH.include?(vendor_lib)
        require 'core_ext'
        require 'infectors'
        require 'sync_runner'
      end

      def init_task
        # sync_all runs sync_groups and sync_users in the same process;
        # initialize (lock, dry-run patches) only once
        return if @ldap_sync_initialized
        @ldap_sync_initialized = true

        # flush output immediately (the admin UI shows the log while it runs)
        $stdout.sync = true

        # only one sync at a time: cron, manual rake calls and the admin buttons
        unless LdapSync::SyncRunner.acquire_lock!
          abort "Another LDAP sync is already running (lock: #{LdapSync::SyncRunner.lock_path}), aborting."
        end

        AuthSourceLdap.running_rake!

        if defined?(ActiveRecord::Base)
          ActiveRecord::Base.logger = Logger.new(STDOUT)
          ActiveRecord::Base.logger.level = Logger::WARN
        end

        if %w(debug error change silent).include? ENV['LOG_LEVEL']
          AuthSourceLdap.trace_level = ENV['LOG_LEVEL'].to_sym
        end

        unless ENV['DRY_RUN'].nil?
          trace "\n!!! Dry-run execution !!!\n"
          # the DryRun modules were never loaded, which made DRY_RUN fail
          LdapSync.const_set(:DryRun, Module.new) unless LdapSync.const_defined?(:DryRun, false)
          require 'dry_run/user'
          require 'dry_run/group'
          User.send :include, LdapSync::DryRun::User
          Group.send :include, LdapSync::DryRun::Group
        end
      end
    end

    def trace(msg)
      return if [:silent, :error, :change].include?(AuthSourceLdap.trace_level)
      puts msg
    end

    namespace :redmine_ldap_sync do
      task :sync_users => 'redmine:plugins:ldap_sync:sync_users'
    end
  end
end
