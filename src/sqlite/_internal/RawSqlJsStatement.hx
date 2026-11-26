package sqlite._internal;

#if js
import haxe.DynamicAccess;
import js.lib.Uint8Array;
import sqlite._internal.RawSqlJsValue;

/**
 * sql.js's `Statement`: a prepared statement.
 * Provided by `RawSqlJsDatabase.prepare` or `iterateStatements`.
 *
 * Errors from SQLite are thrown as `RawSqlJsError`.
 */
extern class RawSqlJsStatement
{
  /**
   * Calls `reset()` (which also clears every binding), then binds `values`.
   * sql.js does not provide an API for binding individual parameters by index, so hxsqljs will have to track that.
   * @return `true` on success.
   */
  function bind(?values:RawSqlJsBindParams):Bool;

  /**
   * Runs `sqlite3_step`.
   * 
   * @return `true` for a row (`SQLITE_ROW`), `false` when done (`SQLITE_DONE`).
   */
  function step():Bool;

  /**
   * Reads the current row. With `params`, binds them and steps first.
   * 
   * @return The row's values in column order (see `RawSqlJsValue`).
   */
  function get(?params:RawSqlJsBindParams, ?config:RawSqlJsGetConfig):Array<RawSqlJsValue>;

  /**
   * Reads a BLOB from a given column, on the current row.
   * 
   * @param index The 0-based column index.
   * @return A new array holding the column's bytes.
   */
  function getBlob(index:Int):Uint8Array;

  /**
   * @return The result column names (`sqlite3_column_name`).
   */
  function getColumnNames():Array<String>;

  /**
   * Like `get`, keyed by column name.
   * A later column overwrites an earlier one with the same name, so avoid redundant names if you can.
   * @return The current row.
   */
  function getAsObject(?params:RawSqlJsBindParams, ?config:RawSqlJsGetConfig):DynamicAccess<RawSqlJsValue>;

  /**
   * @return The SQL text the statement was prepared from (`sqlite3_sql`).
   */
  function getSQL():String;

  /**
   * @return The SQL with literals replaced by `?` (`sqlite3_normalized_sql`).
   */
  function getNormalizedSQL():String;

  /**
   * Binds `values` if given, steps once, then resets.
   * @return The result of `reset()`.
   */
  function run(?values:RawSqlJsBindParams):Bool;

  /**
   * Frees the memory of bound text and blobs, then runs `sqlite3_clear_bindings` and `sqlite3_reset`.
   * Never throws, so the error of a failed step is lost here.
   * @return `true` if both returned `SQLITE_OK`.
   */
  function reset():Bool;

  /**
   * Frees the memory of bound text and blobs without clearing the bindings.
   * Only safe once SQLite no longer reads them (after `reset()`).
   */
  function freemem():Void;

  /**
   * Finalizes the statement (`sqlite3_finalize`) and removes it from its database.
   * @return `true` if finalizing returned `SQLITE_OK`, which is `false` when the last step failed.
   */
  function free():Bool;
}
#end
