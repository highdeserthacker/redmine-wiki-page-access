# frozen_string_literal: true

class CreateWikiPageAccessTables < ActiveRecord::Migration[7.2]
  def change
    create_table :wiki_page_access_restrictions do |t|
      t.integer :project_id, :null => false
      t.integer :principal_id, :null => false          # a user (groups: not in 1.0)
      t.integer :created_by_id
      t.integer :updated_by_id
      t.datetime :created_on
      t.datetime :updated_on
    end
    add_index :wiki_page_access_restrictions, [:project_id, :principal_id], :unique => true,
              :name => 'index_wpa_restrictions_on_project_and_principal'
    add_index :wiki_page_access_restrictions, :principal_id

    create_table :wiki_page_access_pages do |t|
      t.integer :restriction_id, :null => false
      t.integer :wiki_page_id, :null => false
      t.boolean :include_children, :null => false, :default => false
    end
    add_index :wiki_page_access_pages, [:restriction_id, :wiki_page_id], :unique => true,
              :name => 'index_wpa_pages_on_restriction_and_page'
    add_index :wiki_page_access_pages, :wiki_page_id

    create_table :wiki_page_access_changes do |t|
      t.integer :project_id, :null => false
      t.integer :principal_id
      t.string :principal_name                         # kept if the user is deleted
      t.integer :user_id                               # who; empty when Redmine did it
      t.string :action, :limit => 30, :null => false
      t.text :before                                   # JSON snapshot of the pages
      t.text :after
      t.datetime :created_on
    end
    add_index :wiki_page_access_changes, :project_id
  end
end
