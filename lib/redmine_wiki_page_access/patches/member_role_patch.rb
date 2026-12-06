# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    module MemberRolePatch
      def self.prepended(base)
        base.class_eval do
          after_create_commit do |member_role|
            member = Member.find_by(:id => member_role.member_id)
            if member&.user_id
              RedmineWikiPageAccess::Lifecycle.sweep(
                WikiPageAccessRestriction.where(:principal_id => member.user_id, :project_id => member.project_id)
              )
            end
          end
        end
      end
    end
  end
end
