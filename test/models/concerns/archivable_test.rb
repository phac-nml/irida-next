# frozen_string_literal: true

require "test_helper"

class ArchivableTest < ActiveSupport::TestCase
  def setup
    @namespace = namespaces_project_namespaces(:project1_namespace)
  end

  test "archive sets archived_at without saving" do
    timestamp = 1.day.ago.change(usec: 0)

    assert @namespace.archivable?
    assert_not @namespace.archived?

    assert_same @namespace, @namespace.archive(timestamp)
    assert @namespace.archived?
    assert_not @namespace.archivable?
    assert_equal timestamp, @namespace.archived_at
    assert_nil @namespace.reload.archived_at
  end

  test "archive! and unarchive! persist the archived state" do
    @namespace.archive!

    assert @namespace.reload.archived?

    @namespace.unarchive!

    assert_not @namespace.reload.archived?
  end

  test "unarchive clears archived_at without saving" do
    @namespace.archive!

    assert_same @namespace, @namespace.unarchive
    assert @namespace.archivable?
    assert @namespace.reload.archived?
  end

  test "archived scope selects archived or non-archived records" do
    @namespace.archive!
    other = namespaces_project_namespaces(:project2_namespace)

    assert_includes Namespaces::ProjectNamespace.archived, @namespace
    assert_not_includes Namespaces::ProjectNamespace.archived, other
    assert_includes Namespaces::ProjectNamespace.archived(false), other
    assert_not_includes Namespaces::ProjectNamespace.archived(false), @namespace
    assert_equal Namespaces::ProjectNamespace.not_archived.ids.sort, Namespaces::ProjectNamespace.archived(false).ids.sort
  end
end
