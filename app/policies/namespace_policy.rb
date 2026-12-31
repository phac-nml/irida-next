# frozen_string_literal: true

# Base policy for namespace authorization
class NamespacePolicy < ApplicationPolicy
  # rubocop:disable-next Metrics/BlockLength
  scope_for :relation do |relation,
                          access_level: Member::AccessLevel.accessible,
                          include_project_namespaces: false,
                          include_route: true,
                          include_shared_links: true|
    type = [ Group.sti_name, Namespaces::UserNamespace.sti_name ]
    type << Namespaces::ProjectNamespace.sti_name if include_project_namespaces

    # The user can access these namespaces and everything below them:
    # their personal namespace, their unexpired memberships at `access_level`, and (with `include_shared_links`)
    # the namespaces shared with a group at or below one of those memberships.
    personal_root = Namespace.where(id: user.namespace&.id)
    member_roots = Namespace.where(id: user.members.not_expired.with_access_level(access_level).select(:namespace_id))
    roots = personal_root.or(member_roots)

    if include_shared_links
      links = NamespaceGroupLink.not_expired.with_group_access_level(access_level)
      # A link counts only if its group is at or below one of the user's memberships.
      linked_groups = Group.where(id: links.select(:group_id)).within(member_roots)
      shared_roots = Namespace.where(id: links.where(group_id: linked_groups.as_ids).select(:namespace_id))
      roots = roots.or(shared_roots)
    end

    scope = relation
            .with(authorized_namespaces: roots.self_and_descendants.where(type:).select(:id))
            .where(Arel.sql("namespaces.id IN (SELECT id FROM authorized_namespaces)"))
    scope = scope.include_route if include_route
    scope
  end

  scope_for :relation, :manageable do |relation, include_project_namespaces: false, include_route: true|
    authorized_scope(relation, type: :relation,
                               scope_options: { access_level: Member::AccessLevel.manageable,
                                                include_project_namespaces: include_project_namespaces,
                                                include_route: include_route })
  end
end
