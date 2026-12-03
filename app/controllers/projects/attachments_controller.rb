# frozen_string_literal: true

module Projects
  # Controller actions for Project Attachments
  class AttachmentsController < Projects::ApplicationController
    include Metadata
    include AttachmentActions

    before_action :page_title

    private

    def view_authorizations
      @allowed_to = {
        create_attachment: allowed_to?(:create_attachment?, @project),
        destroy_attachment: allowed_to?(:destroy_attachment?, @project),
        preview_attachment: allowed_to?(:view_attachments?, @project)
      }
    end

    def set_namespace
      @namespace = @project.namespace
    end

    def set_authorization_object
      @authorize_object = @project
    end

    def current_page
      @current_page = t(:'projects.sidebar.files')
    end

    def context_crumbs
      super
      @context_crumbs +=
        [ {
          name: t(:'projects.sidebar.files'),
          path: namespace_project_attachments_path(@project.parent, @project)
        } ]
    end

    def page_title
      @title = [ t(:'projects.sidebar.files'), project_title ].join(" · ")
    end
  end
end
