package sqlite._internal;

#if js
import haxe.Constraints.Function;
import haxe.DynamicAccess;
import js.lib.Uint8Array;
import sqlite._internal.RawSqlJsValue;

/**
 * One result set of `RawSqlJsDatabase.exec`.
 */
typedef RawSqlJsQueryResult =
{
  var columns:Array<String>;
  var values:Array<Array<RawSqlJsValue>>;
}

/**
 * The functions of a custom aggregate (see `RawSqlJsDatabase.create_aggregate`).
 */
typedef RawSqlJsAggregate =
{
  /**
   * Returns the initial state. Defaults to returning `null`.
   */
  var ?init:() -> Any;

  /**
   * Called per row as `step(state, arg1, arg2, ...)` and returns the new state.
   * The number of SQL arguments is `step.length - 1`.
   */
  var step:Function;

  /**
   * Turns the final state into the result. Defaults to returning the state.
   */
  var ?finalize:(state:Any) -> RawSqlJsValue;
}

/**
 * sql.js's `Database`: an SQLite connection to a database in the module's in-memory file system.
 * Provided by `RawSqlJs.newDatabase`.
 *
 * @throws RawSqlJsError for errors from SQLite.
 * @throws String for internal errors from sql.js.
 */
extern class RawSqlJsDatabase
{
  /**
   * Runs every statement in the query.
   * If `params` are provided, binds them to the first statement, then stops.
   * 
   * @param sql The query to perform.
   * @return This database.
   */
  function run(sql:String, ?params:RawSqlJsBindParams):RawSqlJsDatabase;

  /**
   * Runs every statement in the query.
   * If `params` are provided, binds them to each statement, then runs them in order.
   * 
   * @param sql The query to perform.
   * @return One entry per statement that returned rows.
   */
  function exec(sql:String, ?params:RawSqlJsBindParams, ?config:RawSqlJsGetConfig):Array<RawSqlJsQueryResult>;

  /**
   * Prepares the first statement in `sql`, calls `callback` with each row as an object keyed by column name,
   * frees the statement, then calls `done`.
   */
  function each(sql:String,
    params:Null<RawSqlJsBindParams>,
    callback:(row:DynamicAccess<RawSqlJsValue>) -> Void,
    ?done:() -> Void,
    ?config:RawSqlJsGetConfig):Void;

  /**
   * Prepares the first statement in `sql` (`sqlite3_prepare_v2`) and binds `params` if given.
   * Anything after the first statement is ignored, and a NUL character ends the SQL.
   * 
   * @return The statement. The database keeps it alive until it is freed or the database is closed.
   */
  function prepare(sql:String, ?params:RawSqlJsBindParams):RawSqlJsStatement;

  /**
   * Prepares the statements in `sql` one at a time.
   * 
   * @return An iterator whose `next()` frees the previous statement before preparing the next.
   */
  function iterateStatements(sql:String):RawSqlJsStatementIterator;

  /**
   * Copies the database with SQLite's online backup API. Open statements are not affected.
   * Throws an `Error` (without `errcode`) on failure, such as during an open write transaction.
   * 
   * @return The database file. Bytes 18 and 19 are set to 1 (rollback journal), so the file never needs a WAL.
   */
  function export():Uint8Array;

  /**
   * Frees every statement and custom function, then closes the connection (`sqlite3_close_v2`).
   * Does nothing if already closed.
   */
  function close():Void;

  /**
   * Does nothing for `SQLITE_OK` (0). Otherwise throws a `RawSqlJsError` with the connection's error message and
   * its extended code, or `returnCode` when the two have different primary codes.
   */
  function handleError(returnCode:Int):Void;

  /**
   * @return `sqlite3_changes`: the rows changed by the most recent INSERT, UPDATE or DELETE.
   */
  function getRowsModified():Int;

  /**
   * Registers a scalar SQL function, replacing one with the same name and argument count.
   * Its argument count is `func.length`. Arguments and the result use `RawSqlJsValue`.
   * @return This database.
   */
  function create_function(name:String, func:Function):RawSqlJsDatabase;

  /**
   * Registers an aggregate SQL function, replacing one with the same name and argument count.
   * @return This database.
   */
  function create_aggregate(name:String,
    aggregateFunctions:RawSqlJsAggregate):RawSqlJsDatabase;

  /**
   * Sets the callback for every row inserted, updated or deleted, replacing the previous one. `null` removes it.
   * `operation` is `"insert"`, `"update"` or `"delete"`. The callback throws if `rowId` exceeds 2^53.
   * @return This database.
   */
  function updateHook(callback:Null<(operation:String, databaseName:String, tableName:String, rowId:Float) -> Void>):RawSqlJsDatabase;
}
#end
