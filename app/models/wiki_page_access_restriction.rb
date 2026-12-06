# frozen_string_literal: true

# One restricted user in one project. Its pages are WikiPageAccessPage rows.
class WikiPageAccessRestriction < ApplicationRecord
  belongs_to :project
  belongs_to :principal
  belongs_to :created_by, :class_name => 'User', :optional => true
  belongs_to :updated_by, :class_name => 'User', :optional => true
  has_many :pages, :class_name => 'WikiPageAccessPage', :foreign_key => :restriction_id,
                   :inverse_of => :restriction, :dependent => :delete_all

  validates :principal_id, :uniqueness => {:scope => :project_id}

  after_commit { RedmineWikiPageAccess::Access.reset! }

  def principal_name
    principal&.name || "##{principal_id}"
  end

  # The pages as stored for the history: id, title at the time, child flag.
  def snapshot
    titles = WikiPage.where(:id => pages.map(&:wiki_page_id)).pluck(:id, :title).to_h
    pages.sort_by {|p| titles[p.wiki_page_id].to_s.downcase}.map do |p|
      {'id' => p.wiki_page_id, 'title' => titles[p.wiki_page_id], 'children' => p.include_children}
    end
  end

  # Replaces the page list with {page id => include_children} and records the
  # change. Returns false if the list is empty (use Remove instead).
  def save_pages(list, user = User.current)
    return false if list.blank?

    before = new_record? ? nil : snapshot
    action = new_record? ? 'created' : 'updated'
    transaction do
      self.created_by ||= user if user&.logged?
      self.updated_by = user if user&.logged?
      save!
      pages.delete_all
      list.each do |page_id, children|
        pages.create!(:wiki_page_id => page_id, :include_children => children ? true : false)
      end
      pages.reset
      WikiPageAccessChange.record(self, action, before, snapshot, user)
    end
    true
  end

  # Deletes the restriction and records why.
  def remove(action, user = User.current)
    transaction do
      WikiPageAccessChange.record(self, action, snapshot, nil, user)
      destroy
    end
  end
end
