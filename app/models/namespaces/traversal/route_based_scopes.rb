# frozen_string_literal: true

module Namespaces
  module Traversal
    # Scopes for traversing namespace routes and resolving ancestor/descendant
    # namespace collections via route path relationships.
    module RouteBasedScopes
      extend ActiveSupport::Concern

      class_methods do # rubocop:disable Metrics/BlockLength
        def as_ids
          select(Namespace.arel_table[:id])
        end

        # Return a relation containing this namespace (or namespaces from the
        # receiver relation) and all ancestor namespaces.
        #
        # Implementation:
        # - Joins each live route of the receiver relation to the live
        #   `ancestral_routes` whose path is one of its self-and-ancestor paths
        #   (see `self_and_ancestor_paths`). Matching by equality lets every
        #   input route look its ancestors up on the unique `routes.path`
        #   index, and matches whole path segments only.
        # - The distinct `ancestral_routes` ids (self + ancestors) are then
        #   used to find matching Namespace records via a join on `:route`.
        #
        # Returns an ActiveRecord::Relation of Namespace records (self + ancestors).
        def self_and_ancestors # rubocop:disable Metrics/AbcSize
          # build sql expression to select the route ids of the self and ancestral groups
          ancestral_routes = Arel::Table.new(Route.table_name, as: "ancestral_routes")
          ancestral_route_ids = Route.arel_table.join(ancestral_routes).on(
            self_and_ancestor_paths_of(ancestral_routes, Route.arel_table[:path])
          ).where(
            Route.arel_table[:source_type].eq(Namespace.sti_name).and(
              Route.arel_table[:source_id].in(select(:id).arel)
            ).and(Route.arel_table[:deleted_at].eq(nil))
          ).project(ancestral_routes[:id]).distinct

          unscoped
            .joins(:route)
            .where(Route.arel_table[:id].in(ancestral_route_ids))
        end
        alias_method :route_based_self_and_ancestors, :self_and_ancestors

        def self_and_ancestor_ids
          self_and_ancestors.as_ids
        end
        alias_method :route_based_self_and_ancestor_ids, :self_and_ancestor_ids

        # Return a relation containing this namespace and all descendant
        # namespaces.
        #
        # Implementation:
        # - Joins an aliased `descendant_routes` table to each route of the
        #   receiver relation, matching the same route or any live route below
        #   it (see `descendant_paths_of`), and constructs a distinct list of
        #   matching route ids which is used to filter namespaces.
        #
        # Returns an ActiveRecord::Relation of Namespace records (self + descendants).
        def self_and_descendants # rubocop:disable Metrics/AbcSize
          # build sql expression to select the route ids of the self and descendant groups
          descendant_routes = Arel::Table.new(Route.table_name, as: "descendant_routes")
          descendant_route_ids = Route.arel_table.join(descendant_routes, Arel::Nodes::OuterJoin).on(
            descendant_routes[:id].eq(Route.arel_table[:id]).or(
              descendant_paths_of(descendant_routes, Route.arel_table[:path])
            )
          ).where(
            Route.arel_table[:source_type].eq(Namespace.sti_name).and(
              Route.arel_table[:source_id].in(select(:id).arel)
            ).and(Route.arel_table[:deleted_at].eq(nil))
          ).project(descendant_routes[:id]).distinct

          unscoped
            .joins(:route)
            .where(Route.arel_table[:id].in(descendant_route_ids))
        end
        alias_method :route_based_self_and_descendants, :self_and_descendants

        def self_and_descendant_ids
          self_and_descendants.as_ids
        end
        alias_method :route_based_self_and_descendant_ids, :self_and_descendant_ids

        # Return the namespaces of the receiver relation that are one of `roots` or lie below one; i.e.
        # `self_and_descendants` of `roots` restricted to the receiver, without expanding every root's subtree.
        #
        # Implementation:
        # - For each live route of the receiver, an EXISTS looks up its self-and-ancestor paths (see
        #   `self_and_ancestor_paths_of`, equality lookups on the unique `routes.path` index) and checks whether
        #   any of them is the live route of a namespace in `roots`.
        #
        # Returns an ActiveRecord::Relation of the receiver's Namespace records within `roots`.
        def within(roots)
          ancestral_routes = Arel::Table.new(Route.table_name, as: "ancestral_routes")
          has_root_ancestor = Arel::SelectManager.new(ancestral_routes).project(1).where(
            self_and_ancestor_paths_of(ancestral_routes, Route.arel_table[:path])
              .and(ancestral_routes[:source_type].eq(Namespace.sti_name))
              .and(ancestral_routes[:source_id].in(roots.as_ids.arel))
          ).exists

          joins(:route).where(has_root_ancestor)
        end

        # Return namespaces that do not have descendants inside the provided
        # collection. This is useful when you want to filter a set of namespaces
        # to only the top-level ones (no child namespaces included).
        #
        # Implementation:
        # - Builds a subquery producing wildcard paths (CONCAT(path, '/%')) for
        #   each joined route and then filters namespaces whose path does not
        #   match ANY of those wildcard patterns using PostgreSQL's `NOT LIKE ALL`
        #   semantics (case-sensitive `NOT LIKE`, since descendant paths share their
        #   ancestor's exact case).
        #
        # Returns an ActiveRecord::Relation of Namespace records that have no
        # descendants within the given relation.
        def without_descendants
          wildcard_path_select =
            joins(:route)
            .select(concat_path_with_wildcard(Route.arel_table[:path])).arel

          joins(:route)
            .where(Route.arel_table[:path].does_not_match(
                     Arel::Nodes::NamedFunction.new("ALL",
                                                    [ Arel::Nodes::NamedFunction.new(
                                                      "ARRAY", [ wildcard_path_select ]
                                                    ) ]), nil, true
                   ))
        end
        alias_method :route_based_without_descendants, :without_descendants

        # Arel condition matching live `routes` rows whose path lies strictly
        # below `path_node`; equivalent to `path LIKE '<path_node>/%'`.
        #
        # A per-row LIKE pattern can't use an index, so a join on it compares
        # every route with every input route. Instead this uses the byte-wise
        # range `path_node/ <= path < path_node0` ('0' is the byte after '/'),
        # whose text_pattern_ops operators (`~>=~`, `~<~`) let each input route
        # do an index range scan on `index_routes_on_path_pattern` regardless
        # of the database collation. That index is partial, hence the
        # `deleted_at IS NULL` condition.
        def descendant_paths_of(routes, path_node)
          lower_bound = concat_path_with_slash(path_node)
          upper_bound = Arel::Nodes::NamedFunction.new("CONCAT", [ path_node, Arel::Nodes::Quoted.new("0") ])

          Arel::Nodes::InfixOperation.new("~>=~", routes[:path], lower_bound)
                                     .and(Arel::Nodes::InfixOperation.new("~<~", routes[:path], upper_bound))
                                     .and(routes[:deleted_at].eq(nil))
        end

        # Arel condition matching live `routes` rows whose path is `path_node` or one of its ancestors'
        # paths; the ancestor counterpart of `descendant_paths_of`.
        #
        # Each candidate path (see `self_and_ancestor_paths`) is an equality lookup on the unique
        # `index_routes_on_path`, and only whole segments match, so a route that merely shares a prefix
        # (abc vs abc-def) is never an ancestor.
        def self_and_ancestor_paths_of(routes, path_node)
          routes[:path].eq(Arel::Nodes::NamedFunction.new("ANY", [ self_and_ancestor_paths(path_node) ]))
                       .and(routes[:deleted_at].eq(nil))
        end

        private

        # Arel ARRAY of `path_node` and its ancestors' paths ('a/b/c' => a/b/c, a/b and a, in no particular
        # order, since it is only matched with `= ANY`): the path's segments with 0..n-1 trailing segments
        # trimmed; the SQL counterpart of Route#split_path_parts. Requires PostgreSQL 14+ for `trim_array`.
        #
        # `path_node` is referenced only once, by the `segments` function scan, which every trimmed path then
        # reads; so an expensive input (such as a scalar subquery) is evaluated once rather than per use:
        #
        #   ARRAY(SELECT array_to_string(trim_array(segments.segments, trimmed.trimmed), '/')
        #         FROM string_to_array(<path_node>, '/') AS segments
        #         INNER JOIN generate_series(0, cardinality(segments.segments) - 1) AS trimmed ON TRUE)
        def self_and_ancestor_paths(path_node)
          segments = Arel::Table.new(:segments)
          trimmed = Arel::Table.new(:trimmed)
          split_path = Arel::Nodes::NamedFunction.new(
            "string_to_array", [ path_node, Arel::Nodes::Quoted.new("/") ]
          ).as(segments.name)
          trim_counts = Arel::Nodes::NamedFunction.new(
            "generate_series", [ Arel::Nodes::Quoted.new(0),
                                 Arel::Nodes::NamedFunction.new("cardinality", [ segments[segments.name] ]) - 1 ]
          ).as(trimmed.name)
          ancestor_path = Arel::Nodes::NamedFunction.new(
            "array_to_string", [ Arel::Nodes::NamedFunction.new("trim_array", [ segments[segments.name],
                                                                                trimmed[trimmed.name] ]),
                                 Arel::Nodes::Quoted.new("/") ]
          )

          # Every segment count pairs with the one `segments` row, so the join condition is always true. A
          # function in FROM is implicitly LATERAL, so `trim_counts` can read `segments` across the join.
          paths = Arel::SelectManager.new(split_path).join(trim_counts).on(Arel::Nodes::True.new)
          Arel::Nodes::NamedFunction.new("ARRAY", [ paths.project(ancestor_path).ast ])
        end
      end
    end
  end
end
