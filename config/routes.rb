# frozen_string_literal: true

resources :projects, :only => [] do
  resources :wiki_page_access_restrictions, :controller => 'wiki_page_access',
                                            :only => [:index, :new, :create, :edit, :update, :destroy]
end
