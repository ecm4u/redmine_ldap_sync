/*
 * Redmine LDAP Sync - JavaScript
 * Updated for Rails 7 / Turbo / Stimulus compatibility
 */

(function() {
  "use strict";

  function show_options(elem, ambit) {
    var selected = $(elem).val();
    var prefix = '#ldap_attributes div.' + ambit;
    if (selected !== '') {
      $(prefix + '.' + selected).show();
      $(prefix + ':not(.' + selected + ')').hide();
    } else {
      $(prefix).hide();
    }
  }

  function show_dyngroups_ttl(elem) {
    if ($(elem).val() == 'enabled_with_ttl')
      $('#dyngroups-cache-ttl').show();
    else
      $('#dyngroups-cache-ttl').hide();
  }

  function initSettings() {
    if ($('#ldap_setting_group_membership').length) {
      show_options($('#ldap_setting_group_membership'), 'membership');
      $('#ldap_setting_group_membership')
        .off('change.ldap keyup.ldap')
        .on('change.ldap keyup.ldap', function() { show_options(this, 'membership'); });
    }

    if ($('#ldap_setting_nested_groups').length) {
      show_options($('#ldap_setting_nested_groups'), 'nested');
      $('#ldap_setting_nested_groups')
        .off('change.ldap keyup.ldap')
        .on('change.ldap keyup.ldap', function() { show_options(this, 'nested'); });
    }

    if ($('#base_settings').length) {
      $('#base_settings').off('change.ldap keyup.ldap').on('change.ldap keyup.ldap', function() {
        var id = $(this).val();
        if (typeof base_settings === 'undefined' || !base_settings[id]) return;
        var hash = base_settings[id];
        for (var k in hash) if (hash.hasOwnProperty(k)) {
          if (k === 'name' || hash[k] === $('#ldap_setting_' + k).val()) continue;
          $('#ldap_setting_' + k).val(hash[k]).change();
        }
      });
    }

    if ($('#ldap_setting_dyngroups').length) {
      show_dyngroups_ttl($('#ldap_setting_dyngroups'));
      $('#ldap_setting_dyngroups')
        .off('change.ldap keyup.ldap')
        .on('change.ldap keyup.ldap', function() { show_dyngroups_ttl(this); });
    }

    $('form[id^="edit_ldap_setting"]')
      .off('submit.ldap')
      .on('submit.ldap', function() {
        var current_tab = $('a[id^="tab-"].selected').attr('id');
        if (current_tab) {
          current_tab = current_tab.substring(4);
          $(this).find('input[name="tab"]').remove();
          $(this).append('<input type="hidden" name="tab" value="' + current_tab + '">');
        }
      });
  }

  // Event delegation - a #commit-test dinamikusan renderelődik tab váltáskor
  // ezért nem közvetlen bind kell, hanem document szintű delegálás
  $(document).off('click.ldaptest').on('click.ldaptest', '#commit-test', function(e) {
    e.preventDefault();
    e.stopPropagation();

    var $btn = $(this);
    var url = $btn.data('test-url');

    if (!url) {
      console.error('LDAP Sync: missing data-test-url on #commit-test');
      return;
    }

    var formData = $('form[id^="edit_ldap_setting"]').serialize();
    var csrfMeta = document.querySelector('meta[name="csrf-token"]');
    var csrfToken = csrfMeta ? csrfMeta.getAttribute('content') : '';

    $('#test-result').text('Running...');
    $btn.prop('disabled', true);

    fetch(url, {
      method: 'PUT',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'X-CSRF-Token': csrfToken,
        'Accept': 'text/plain',
        'X-Requested-With': 'XMLHttpRequest'
      },
      body: formData
    })
    .then(function(response) { return response.text(); })
    .then(function(data) {
      $('#test-result').text(data || 'No result');
    })
    .catch(function(err) {
      $('#test-result').text('Error: ' + err.message);
    })
    .finally(function() {
      $btn.prop('disabled', false);
    });
  });

  // Enter billentyű a test mezőkben
  $(document).off('keydown.ldaptest').on('keydown.ldaptest', 'input[name^="ldap_test"]', function(e) {
    if (e.which == 13) {
      $('#commit-test').click();
      e.preventDefault();
    }
  });


  // Dry run / Run now: the server starts the sync in a separate process
  // (LdapSync::SyncRunner); we poll its state and output until it finishes.
  function ldapSyncSetState($box, state, text) {
    $('#ldap-sync-state').text(text || $box.data('msg-' + state) || state);
  }

  function ldapSyncDone() {
    $('.ldap-sync-btn').prop('disabled', false);
  }

  function ldapSyncError($box, r) {
    return r.json().catch(function() { return {}; }).then(function(body) {
      ldapSyncSetState($box, 'failed', body.error || ('HTTP ' + r.status));
      ldapSyncDone();
    });
  }

  function ldapSyncPoll($box, id) {
    var url = $box.data('status-url') + '?run_id=' + encodeURIComponent(id);
    fetch(url, { headers: { 'Accept': 'application/json' }, cache: 'no-store' })
      .then(function(r) {
        if (!r.ok) { return ldapSyncError($box, r); }
        return r.json().then(function(st) {
          var $out = $('#ldap-sync-output');
          $out.text(st.output);
          $out.scrollTop($out[0].scrollHeight);
          ldapSyncSetState($box, st.state);
          if (st.state === 'running') {
            setTimeout(function() { ldapSyncPoll($box, id); }, 2000);
          } else {
            ldapSyncDone();
          }
        });
      })
      .catch(function(err) {
        ldapSyncSetState($box, 'failed', 'Error: ' + err.message);
        ldapSyncDone();
      });
  }

  $(document).off('click.ldapsync').on('click.ldapsync', '.ldap-sync-btn', function(e) {
    e.preventDefault();
    var $box = $('#ldap-sync-box');
    var dryRun = String($(this).data('dry-run')) === '1';
    if (!dryRun && !window.confirm($box.data('confirm'))) { return; }

    $('.ldap-sync-btn').prop('disabled', true);
    $('#ldap-sync-output').text('').show();
    ldapSyncSetState($box, 'starting');

    fetch($box.data('run-url'), {
      method: 'POST',
      headers: {
        'X-CSRF-Token': $('meta[name="csrf-token"]').attr('content'),
        'Accept': 'application/json',
        'Content-Type': 'application/x-www-form-urlencoded'
      },
      body: 'dry_run=' + (dryRun ? '1' : '0')
    })
    .then(function(r) {
      if (!r.ok) { return ldapSyncError($box, r); }
      return r.json().then(function(body) { ldapSyncPoll($box, body.id); });
    })
    .catch(function(err) {
      ldapSyncSetState($box, 'failed', 'Error: ' + err.message);
      ldapSyncDone();
    });
  });


  // Tab váltás logika - Schedule tabnál elrejtjük a fő form Save gombját
  // Scoped to the LDAP settings page: an unscoped '.tabs a' handler returning
  // false breaks all link-based tabs (e.g. repository View/History/Annotate)
  // if this script is ever loaded on other pages again.
  $(document).off('click.tabswitch').on('click.tabswitch', 'body.controller-ldap_settings .tabs a', function() {
    var tabName = $(this).attr('id').replace('tab-', '');
    // Tab tartalmak váltása
    $('.tab-content').hide();
    $('#tab-content-' + tabName).show();
    // Save gomb láthatósága
    if (tabName === 'Schedule') {
      $('#main-form-submit').hide();
    } else {
      $('#main-form-submit').show();
    }
    // Tab kiválasztás jelölése
    $('.tabs a').removeClass('selected');
    $(this).addClass('selected');
    return false;
  });

  // Turbo és hagyományos ready - mindkettő
  document.addEventListener('turbo:load', initSettings);
  document.addEventListener('turbo:render', initSettings);
  $(document).ready(initSettings);

})();
