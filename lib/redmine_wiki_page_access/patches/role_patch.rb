# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    module RolePatch
      def self.prepended(base)
        base.class_eval do
          after_update_commit do |role|
            RedmineWikiPageAccess::Lifecycle.sweep if role.saved_change_to_permissions?
          end
        end
      end
    end
  end
end
