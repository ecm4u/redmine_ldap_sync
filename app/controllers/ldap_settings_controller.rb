# encoding: utf-8
require 'sync_runner'

class LdapSettingsController < ApplicationController
  layout 'admin'
  menu_item :ldap_sync

  before_action :require_admin
  before_action :find_ldap_setting, :only => [:show, :edit, :update, :test, :enable, :disable, :run_now, :run_status]
  before_action :update_ldap_setting_from_params, :only => [:edit, :update, :test]

  if respond_to? :skip_before_action
    skip_before_action :verify_authenticity_token, :if => :js_request?
  end

  def index
    @ldap_settings = LdapSetting.all
    respond_to do |format|
      format.html
    end
  end

  def base_settings
    respond_to do |format|
      format.js
    end
  end

  def show
    redirect_to edit_ldap_setting_path(@ldap_setting)
  end

  def edit
    respond_to do |format|
      format.html
    end
  end

  def disable
    @ldap_setting.disable!
    flash[:notice] = l(:text_ldap_setting_successfully_updated)
    redirect_to_referer_or ldap_settings_path
  end

  def enable
    @ldap_setting.active = true
    respond_to do |format|
      if @ldap_setting.save
        format.html { flash[:notice] = l(:text_ldap_setting_successfully_updated); redirect_to_referer_or ldap_settings_path }
      else
        format.html { flash[:error] = l(:error_cannot_enable_with_invalid_settings); redirect_to_referer_or ldap_settings_path }
      end
    end
  end

  def test
    return render 'ldap_setting_invalid' unless @ldap_setting.valid?

    ldap_test = params[:ldap_test] || {}
    users  = ldap_test.fetch(:test_users, '').to_s.split(',')
    groups = ldap_test.fetch(:test_groups, '').to_s.split(',')
    [users, groups].each { |l| l.map(&:strip).reject(&:blank?) }

    @test = LdapTest.new(@ldap_setting)
    @test.bind_user     = ldap_test[:bind_user]
    @test.bind_password = ldap_test[:bind_password]

    if @test.valid?
      @test.run_with_users_and_groups(users, groups)
    else
      render 'ldap_test_invalid'
    end
  end

  def update
    respond_to do |format|
      if @ldap_setting.save
        format.html { flash[:notice] = l(:text_ldap_setting_successfully_updated); redirect_to_referer_or ldap_settings_path }
      else
        format.html { render 'edit' }
      end
    end
  end

  # Starts the sync (or a dry run) of all LDAP servers in a separate process;
  # see LdapSync::SyncRunner. Returns the run id for run_status.
  def run_now
    if LdapSync::SyncRunner.running?
      render :json => { :error => l(:text_ldap_sync_already_running) }, :status => :conflict
    else
      id = LdapSync::SyncRunner.start(:dry_run => params[:dry_run] == '1')
      render :json => { :id => id }
    end
  rescue => e
    Rails.logger.error "LdapSync run_now failed: #{e.message}\n#{e.backtrace.first(5).join("\n")}"
    render :json => { :error => e.message }, :status => :internal_server_error
  end

  # State and output of a run started by run_now
  def run_status
    status = LdapSync::SyncRunner.status(params[:run_id])
    if status
      render :json => status
    else
      render :json => { :error => 'run not found' }, :status => :not_found
    end
  rescue ArgumentError
    render :json => { :error => 'invalid run id' }, :status => :bad_request
  end

  private

    def js_request?
      request.format.js?
    end

    def update_ldap_setting_from_params
      %w(user group).each do |e|
        params[:ldap_setting]["#{e}_fields_to_sync"] = params["#{e}_fields_to_sync"]
        params[:ldap_setting]["#{e}_ldap_attrs"]     = params["#{e}_ldap_attrs"]
      end if params[:ldap_setting]
      @ldap_setting.safe_attributes = params[:ldap_setting] if params[:ldap_setting]
    end

    def find_ldap_setting
      @ldap_setting = LdapSetting.find_by_auth_source_ldap_id(params[:id])
      render_404 if @ldap_setting.nil?
    end
end
