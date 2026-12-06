# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    module UserPatch
      def self.prepended(base)
        base.class_eval do
          after_update_commit do |user|
            if user.saved_change_to_admin? && user.admin?
              RedmineWikiPageAccess::Lifecycle.sweep(WikiPageAccessRestriction.where(:principal_id => user.id))
            end
          end
          after_destroy {|user| RedmineWikiPageAccess::Lifecycle.user_destroyed(user)}
        end
      end
    end
  end
end
