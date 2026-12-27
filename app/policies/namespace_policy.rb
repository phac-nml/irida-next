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

    # Collect the roots the user can access (their personal namespace, their memberships and the namespaces
    # shared with a group at or below one of their memberships) and expand them once. Nested roots aren't
    # dropped with `without_descendants`: `self_and_descendants` already de-duplicates, and a nested root costs
    # one index probe, which is cheaper than that filter's pattern scan over the roots evaluated a second time.
    member_roots = Namespace.where(id: user.members.not_expired.with_access_level(access_level).select(:namespace_id))
    roots = Namespace.where(id: user.namespace&.id).or(member_roots)

    if include_shared_links
      links = NamespaceGroupLink.not_expired.with_group_access_level(access_level)
      shared_groups = Group.where(id: links.select(:group_id)).within(member_roots)
      roots = roots.or(Namespace.where(id: links.where(group_id: shared_groups.as_ids).select(:namespace_id)))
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
