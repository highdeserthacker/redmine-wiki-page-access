# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # Page visibility, the limits on new pages and moves for restricted users,
    # and keeping the lists in step when pages change.
    module WikiPagePatch
      ERROR_KEYS = %i(rwpa_error_new_page rwpa_error_move rwpa_error_move_wiki).freeze

      def self.prepended(base)
        base.class_eval do
          validate :rwpa_validate_restricted_change
          after_save { RedmineWikiPageAccess::Access.reset! }
          after_destroy {|page| RedmineWikiPageAccess::Lifecycle.page_destroyed(page)}
        end
      end

      def visible?(user = User.current)
        super && RedmineWikiPageAccess::Access.page_visible?(user, self)
      end

      private

      # A restricted user adds pages only under a listed page with
      # child pages. A move keeps the page among the user's
      # pages and never puts it under a page they can't see. No moves to
      # another project's wiki.
      def rwpa_validate_restricted_change
        access = RedmineWikiPageAccess::Access
        user = User.current
        if persisted? && wiki_id_changed?
          errors.add(:base, ::I18n.t(:rwpa_error_move_wiki)) if wiki_id_was && access.allowed_ids(user, wiki_id_was)
          return
        end
        allowed = wiki_id && access.allowed_ids(user, wiki_id)
        return unless allowed

        if new_record?
          unless access.child_visible_under?(user, wiki_id, parent_id)
            errors.add(:base, ::I18n.t(:rwpa_error_new_page))
          end
        elsif parent_id_changed?
          parent_ok = parent_id.nil? || allowed.include?(parent_id)
          kept = access.listed?(user, wiki_id, id) || access.child_visible_under?(user, wiki_id, parent_id)
          errors.add(:base, ::I18n.t(:rwpa_error_move)) unless parent_ok && kept
        end
      end
    end
  end
end
