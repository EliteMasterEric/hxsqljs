package sqlite._internal;

#if js
/**
 * A result of `RawSqlJsStatementIterator.next()`.
 */
typedef RawSqlJsStatementIteratorResult =
{
  var done:Bool;

  /**
   * The next statement, when `done` is `false`.
   */
  var ?value:RawSqlJsStatement;
}

/**
 * sql.js's `StatementIterator`, provided by `RawSqlJsDatabase.iterateStatements`.
 */
extern class RawSqlJsStatementIterator
{
  /**
   * Frees the previous statement, then prepares the next one.
   * A statement that fails to prepare throws, and ends the iteration.
   * @return The next statement, or `done` once only whitespace and comments remain.
   */
  function next():RawSqlJsStatementIteratorResult;

  /**
   * @return The SQL after the most recently prepared statement, or, after a failure, from the failed statement on.
   */
  function getRemainingSQL():String;

  /**
   * The iterator protocol's `return()`: frees the current statement and ends the iteration.
   * @return `{done: true}`.
   */
  @:native("return")
  function stop():RawSqlJsStatementIteratorResult;
}
#end
