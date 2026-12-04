# encoding: utf-8
module LdapSync
  class Hooks < Redmine::Hook::ViewListener

    # Only the stylesheet is needed globally (admin menu icon).
    # ldap_settings.js is included by the ldap_settings views themselves.
    #
    # Scheduled synchronization is no longer triggered from page renders;
    # run `rake redmine:plugins:ldap_sync:sync_all` from cron instead.
    def view_layouts_base_html_head(context = {})
      stylesheet_link_tag('ldap_sync.css', :plugin => 'redmine_ldap_sync')
    end

  end
end
