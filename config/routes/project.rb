# frozen_string_literal: true

constraints(::Constraints::ProjectUrlConstrainer.new) do
  scope(path: "*namespace_id/:project_id",
        constraints: { namespace_id: Irida::PathRegex.full_namespace_route_regex,
                       project_id: Irida::PathRegex.project_route_regex },
        module: :projects,
        as: :namespace_project) do
    get "/", action: :show
    patch "/", action: :update
    put "/", action: :update
    delete "/", action: :destroy

    # Begin on /-/ scope.
    # Use this for all project routes.
    scope "-" do
      match :activity, via: %i[get post]
      get :edit
      post :transfer
      resources :members, only: %i[create destroy index new update edit]
      resources :attachments, only: %i[create destroy index new] do
        get :new_destroy
      end

      resources :bots, only: %i[create destroy index new] do
        get :destroy_confirmation
        resources :personal_access_tokens, module: :bots, only: %i[index new create] do
          collection do
            get :inactive
          end
          member do
            delete :revoke
            get :revoke_confirmation
            put :rotate
            get :rotate_confirmation
          end
        end
      end

      if Irida::Pipelines.instance.pipelines.any?
        resources :automated_workflow_executions do
          member do
            get :trigger
            post :launch
          end
        end

        resources :workflow_executions, only: %i[index destroy show edit update] do
          member do
            put :cancel
            get :destroy_confirmation
          end
          collection do
            get :select
            get :destroy_multiple_confirmation
            post :destroy_multiple
            post :list
            get :cancel_multiple_confirmation
            post :cancel_multiple
          end
        end
      end

      resources :group_links, only: %i[create destroy update index new edit]
      resources :metadata_templates do
        collection do
          get :list
        end
      end
      resources :samples do
        scope module: :samples, as: :samples do
          collection do
            resource :file_import, module: :metadata, only: %i[create new]
            resource :spreadsheet_import, only: %i[create new]
          end
        end
        collection do
          get :rows, defaults: { format: :json }
          get :select
          post :search
          post :metadata_template
        end
        resources :attachments, module: :samples, only: %i[index new create destroy] do
          scope module: :attachments, as: :attachments do
            collection do
              resource :concatenation, only: %i[create new]
              resource :deletion, only: %i[new destroy]
            end
          end
          collection do
            get :select
            post :list
          end
          get :new_destroy
        end
        resource :metadata, module: :samples, only: %i[new edit destroy] do
          scope module: :metadata, as: :metadata do
            collection do
              resource :field, only: %i[update create] do
                get :editable
                patch :update_value
              end
            end
            collection do
              resource :deletion, only: %i[new destroy]
            end
          end
        end

        get :view_history_version
      end

      get "/history" => "history#index", as: :history
      get "/history/new" => "history#new", as: :view_history
    end
  end
end
