# frozen_string_literal: true

# Lets constant route path prefix matches (`path LIKE 'group/%'`) use an index range scan
# regardless of the database collation; the default btree index only supports this under "C".
class AddPathPatternIndexToRoutes < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :routes, :path, name: "index_routes_on_path_pattern", opclass: :text_pattern_ops,
                              where: "deleted_at IS NULL", algorithm: :concurrently, if_not_exists: true
  end
end
