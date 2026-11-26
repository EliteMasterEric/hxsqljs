package sqlite._internal;

#if js
/**
 * The `Error` sql.js throws for a failed SQLite call.
 * Provided by `RawSqlJsDatabase.handleError`.
 * sql.js also sometimes throws plain `Error`s without these fields, and plain strings, for its own checks.
 */
@:native("Error")
extern class RawSqlJsError extends js.lib.Error
{
  /**
   * The extended result code, or the primary code when SQLite's extended code had a different primary code.
   */
  var errcode(default, null):Null<Int>;

  /**
   * The name of `errcode`, such as `"SQLITE_CONSTRAINT_UNIQUE"`.
   */
  var code(default, null):Null<String>;
}
#end
