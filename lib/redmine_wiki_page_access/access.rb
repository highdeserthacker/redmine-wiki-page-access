# frozen_string_literal: true

require 'set'

module RedmineWikiPageAccess
  # The access rule. Every patch asks here, and only ever narrows what core
  # Redmine allows (core check && this check).
  #
  # A user is restricted in a project when a WikiPageAccessRestriction exists
  # for them there, unless they are an administrator or have Edit project
  # (they could lift it; such restrictions are deleted, see Lifecycle).
  # A restricted user sees the listed pages, plus all descendants of those
  # listed "with child pages", by the live parent links.
  module Access
    module_function

    # {wiki id => {:restriction, :listed => {page id => include_children}}}
    # for the restrictions in effect for the user. Cached per request.
    def rules_for(user)
      return {} unless user.is_a?(::User) && user.logged? && !user.admin?
      return {} unless RedmineWikiPageAccess.ready?

      cache = (Current.rules ||= {})
      cache[user.id] ||= load_rules(user)
    end

    def load_rules(user)
      rules = {}
      ::WikiPageAccessRestriction.where(:principal_id => user.id).
        preload(:pages, :project => :wiki).each do |restriction|
        project = restriction.project
        wiki = project&.wiki
        next if wiki.nil?
        next if user.allowed_to?(:edit_project, project)

        rules[wiki.id] = {
          :restriction => restriction,
          :listed => restriction.pages.to_h {|p| [p.wiki_page_id, p.include_children]}
        }
      end
      rules
    end

    def reset!
      Current.rules = nil
      Current.users_by_page = nil
    end

    def wiki_id_of(wiki_or_id)
      wiki_or_id.is_a?(::Wiki) ? wiki_or_id.id : wiki_or_id
    end

    # True if the user has any restriction in effect anywhere.
    def restricted_anywhere?(user)
      rules_for(user).any?
    end

    def restricted?(user, project)
      wiki = project&.wiki
      !wiki.nil? && rules_for(user).key?(wiki.id)
    end

    # Set of page ids the user may see in the wiki, or nil if unrestricted.
    def allowed_ids(user, wiki_or_id)
      rule = rules_for(user)[wiki_id_of(wiki_or_id)]
      return nil if rule.nil?

      rule[:allowed] ||= expand(wiki_id_of(wiki_or_id), rule[:listed])
    end

    # Listed pages plus the descendants of those listed with child pages.
    def expand(wiki_id, listed)
      ids = Set.new(listed.keys)
      roots = listed.select {|_, children| children}.keys
      return ids if roots.empty?

      children = children_map(wiki_id)
      stack = roots.dup
      seen = Set.new(roots)
      while (id = stack.pop)
        (children[id] || []).each do |child_id|
          next unless seen.add?(child_id)

          ids << child_id
          stack << child_id
        end
      end
      ids
    end

    def children_map(wiki_id)
      map = Hash.new {|h, k| h[k] = []}
      ::WikiPage.where(:wiki_id => wiki_id).pluck(:id, :parent_id).each do |id, parent_id|
        map[parent_id] << id if parent_id
      end
      map
    end

    def parent_map(wiki_id)
      ::WikiPage.where(:wiki_id => wiki_id).pluck(:id, :parent_id).to_h
    end

    def page_visible?(user, page)
      return true if page.nil? || page.new_record?

      allowed = allowed_ids(user, page.wiki_id)
      allowed.nil? || allowed.include?(page.id)
    end

    # True if the page itself is on the user's list.
    def listed?(user, wiki_id, page_id)
      rule = rules_for(user)[wiki_id]
      rule.nil? || rule[:listed].key?(page_id)
    end

    # True if a page placed under parent_id would be visible to the user
    # through a listed page "with child pages" (parent_id itself or above).
    # Used for new pages and moves.
    def child_visible_under?(user, wiki_id, parent_id)
      rule = rules_for(user)[wiki_id]
      return true if rule.nil?
      return false if parent_id.nil?

      flagged = rule[:listed].select {|_, children| children}.keys.to_set
      return false if flagged.empty?

      parents = parent_map(wiki_id)
      seen = Set.new
      id = parent_id
      while id && seen.add?(id)
        return true if flagged.include?(id)

        id = parents[id]
      end
      false
    end

    # SQL condition on wiki_pages hiding what the user may not see, or nil
    # when the user has no restriction. Uses only wiki_pages columns.
    def sql_condition(user, table = ::WikiPage.table_name)
      rules = rules_for(user)
      return nil if rules.empty?

      allowed = rules.keys.flat_map {|wiki_id| allowed_ids(user, wiki_id).to_a}
      wiki_ids = rules.keys.join(',')
      if allowed.empty?
        "(#{table}.wiki_id NOT IN (#{wiki_ids}))"
      else
        "(#{table}.wiki_id NOT IN (#{wiki_ids}) OR #{table}.id IN (#{allowed.map(&:to_i).join(',')}))"
      end
    end

    # For Edit project holders: {page id => [user names]} of the restricted
    # users who can see each page of the wiki (lock icon, sidebar).
    def users_by_page(wiki)
      return {} unless RedmineWikiPageAccess.ready?

      cache = (Current.users_by_page ||= {})
      cache[wiki.id] ||= begin
        map = Hash.new {|h, k| h[k] = []}
        ::WikiPageAccessRestriction.where(:project_id => wiki.project_id).
          preload(:pages, :principal).each do |restriction|
          listed = restriction.pages.to_h {|p| [p.wiki_page_id, p.include_children]}
          expand(wiki.id, listed).each {|id| map[id] << restriction.principal_name}
        end
        map.each_value(&:sort!)
        map
      end
    end

    # Whether the current user manages restrictions in the project.
    def manager?(user, project)
      !project.nil? && user.allowed_to?(:edit_project, project) && project.module_enabled?(:wiki)
    end
  end
end
