# frozen_string_literal: true

# History of restrictions: who changed what, when, before and after.
class WikiPageAccessChange < ApplicationRecord
  ACTIONS = %w(created updated removed page_deleted member_left now_edit_project now_admin user_deleted).freeze

  belongs_to :project
  belongs_to :principal, :optional => true
  belongs_to :user, :optional => true

  def self.record(restriction, action, before, after, user = User.current)
    create!(:project_id => restriction.project_id,
            :principal_id => restriction.principal_id,
            :principal_name => restriction.principal_name,
            :user_id => (user&.logged? ? user.id : nil),
            :action => action,
            :before => before&.to_json,
            :after => after&.to_json,
            :created_on => Time.now)
  end

  def before_pages
    parse(before)
  end

  def after_pages
    parse(after)
  end

  def self.describe(pages)
    return '' if pages.blank?

    pages.map {|p| p['children'] ? "#{p['title']} (+ child pages)" : p['title'].to_s}.join(', ')
  end

  private

  def parse(json)
    json.present? ? JSON.parse(json) : nil
  rescue JSON::ParserError
    nil
  end
end
