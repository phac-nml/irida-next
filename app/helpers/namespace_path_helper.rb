# frozen_string_literal: true

# Helper for namespace paths
module NamespacePathHelper
  def namespace_path(namespace)
    return if namespace.nil? || namespace.deleted?

    if namespace&.group_namespace?
      helpers.group_path(namespace)
    elsif namespace&.project_namespace?
      helpers.namespace_project_path(namespace.parent_full_path, namespace.project)
    end
  end
end
