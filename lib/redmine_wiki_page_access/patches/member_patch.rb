# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    module MemberPatch
      def self.prepended(base)
        base.class_eval do
          after_destroy_commit {|member| RedmineWikiPageAccess::Lifecycle.member_destroyed(member)}
        end
      end
    end
  end
end
