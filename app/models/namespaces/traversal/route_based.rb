# frozen_string_literal: true

module Namespaces
  module Traversal
    # Provides route-based traversal helpers for namespace hierarchies.
    module RouteBased
      extend ActiveSupport::Concern
      include RouteBasedScopes

      def ancestors
        return self.class.none if parent_id.blank?

        self_and_ancestors.where.not(id:)
      end
      alias route_based_ancestors ancestors

      def ancestor_ids
        ancestors.as_ids
      end
      alias route_based_ancestor_ids ancestor_ids

      def self_and_ancestors
        return self.class.where(id:) if parent_id.blank?

        self_and_ancestors_of_type(self.class.sti_name)
      end
      alias route_based_self_and_ancestors self_and_ancestors

      # Return namespaces whose routes are ancestors of the current namespace
      # (filtered by the provided STI `types`). This variant accepts an explicit
      # set of types and is used by `self_and_ancestors` to restrict results to
      # particular namespace subtypes (e.g. Group, ProjectNamespace).
      #
      # Implementation details:
      # - Reads the namespace's own route path from the database (its live route, or its latest
      #   soft-deleted one so a namespace being destroyed still resolves its live ancestors) and matches
      #   live routes at that path or its ancestors' paths (see `self_and_ancestor_paths_of`).
      #
      # @param types [Array<String>, String] STI type(s) to filter the namespaces
      # @return [ActiveRecord::Relation<Namespace>] matching ancestor namespaces of the given types
      def self_and_ancestors_of_type(types)
        routes = Route.arel_table
        own_path = Arel::Nodes::Grouping.new(
          routes.project(routes[:path])
                .where(routes[:source_id].eq(id).and(routes[:source_type].eq(Namespace.sti_name)))
                .order(routes[:deleted_at].desc.nulls_first).take(1)
        )

        Namespace.joins(:route)
                 .where(self.class.self_and_ancestor_paths_of(routes, own_path))
                 .where(type: types)
      end
      alias route_based_self_and_ancestors_of_type self_and_ancestors_of_type

      def self_and_ancestor_ids
        self_and_ancestors.as_ids
      end
      alias route_based_self_and_ancestor_ids self_and_ancestor_ids

      def descendants
        self_and_descendants.where.not(id:)
      end
      alias route_based_descendants descendants

      def self_and_descendants
        self_and_descendants_of_type(self.class.sti_name)
      end
      alias route_based_self_and_descendants self_and_descendants

      # Return namespaces whose routes are descendants of the current namespace
      # (filtered by the provided STI `types`). This variant accepts an explicit
      # set of types and is used by `self_and_descendants` to restrict results to
      # particular namespace subtypes (e.g. Group, ProjectNamespace).
      #
      # Implementation details:
      # - Matches routes whose `path` equals the current namespace's `full_path`
      #   or begins with `full_path/`, using case-sensitive SQL `LIKE` with a
      #   trailing '/%' wildcard. Descendant route paths are built from the
      #   ancestor's stored path, so they share its exact case; `LIKE` (unlike
      #   `ILIKE`) lets the planner use an index range scan. `_` in `full_path`
      #   (the only LIKE wildcard a path may contain) is escaped so it matches
      #   literally.
      #
      # @param types [Array<String>, String] STI type(s) to filter the namespaces
      # @return [ActiveRecord::Relation<Namespace>] matching descendant namespaces of the given types
      def self_and_descendants_of_type(types)
        route_path = Route.arel_table[:path]
        descendant_pattern = "#{Route.escape_like(full_path)}/%"

        Namespace.joins(:route)
                 .where(route_path.eq(full_path).or(route_path.matches(descendant_pattern, nil, true)))
                 .where(type: types)
      end

      def self_and_descendant_ids
        self_and_descendants.as_ids
      end
      alias route_based_self_and_descendant_ids self_and_descendant_ids
    end
  end
end
