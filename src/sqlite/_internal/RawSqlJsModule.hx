package sqlite._internal;

#if js
import haxe.DynamicAccess;

/**
 * The module `initSqlJs` resolves to.
 */
extern class RawSqlJsModule
{
  /**
   * The `Database` class. Construct it with `RawSqlJs.newDatabase`.
   */
  var Database(default, null):Class<RawSqlJsDatabase>;

  /**
   * SQLite's `SQLITE_*` constants by name, such as `SQLITE_CONSTRAINT_UNIQUE` (2067).
   */
  var constants(default, null):DynamicAccess<Int>;
}
#end
