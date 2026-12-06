# frozen_string_literal: true

# bin/rails treasury:audit
#
# Enqueues AuditVaultsJob, which emits a VaultAuditedEvent for every vault.
namespace :treasury do
  desc "Audit every vault in the background"
  task audit: :environment do
    AuditVaultsJob.perform_later
  end
end
