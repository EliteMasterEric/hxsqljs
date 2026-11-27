package sqlite;

#if js
import haxe.Exception;
import haxe.Int64;
import haxe.io.Bytes;
import js.lib.Uint8Array;
import sqlite._internal.RawBigInt;
import sqlite._internal.RawFinalizationRegistry;
import sqlite._internal.RawSqlJsDatabase;
import sqlite._internal.RawSqlJsStatement;
import sqlite._internal.RawSqlJsValue;
import sqlite._internal.SQLParameters;

/**
 * Represents an SQLite database that is currently loaded.
 *
 * Call `SQLiteDatabase.prepare(sql)` to create a prepared statement, bind values to it, then execute the query.
 */
@:allow(sqlite.SQLiteStatement)
class SQLiteDatabase
{
  /**
   * Closes databases whose wrapper was garbage collected without `close()`.
   * The held value is the raw database, which doesn't reference the wrapper.
   */
  private static final finalizer:RawFinalizationRegistry<RawSqlJsDatabase> = new RawFinalizationRegistry(onCollected);

  /**
   * The sql.js database.
   */
  private var db:RawSqlJsDatabase;

  /**
   * Set by `close()`. Statements check it too, since closing the database frees them.
   */
  private var closed:Bool = false;

  /**
   * Use `SQLite.open()` or `SQLite.openFromBytes()` to get a database.
   */
  @:allow(sqlite.SQLite)
  private function new(db:RawSqlJsDatabase)
  {
    this.db = db;
    finalizer.register(this, db, this);
  }

  private static function onCollected(db:RawSqlJsDatabase):Void
  {
    // Nothing can catch an error from a finalizer, and a failed close leaves nothing to clean up.
    try
    {
      db.close();
    }
    catch (e:Exception) {}
  }

  /**
   * Closes every open statement of this database, then closes the database.
   */
  public function close():Void
  {
    if (closed) return;

    try
    {
      // sql.js frees every statement of the database first.
      db.close();
    }
    catch (e:Exception)
    {
      throw SQLiteException.fromJs(e);
    }
    closed = true;
    finalizer.unregister(this);
  }

  /**
   * Prepare a single SQL statement, to bind arguments and execute.
   * Throws `MISUSE` if `sql` contains no statement, more than one, or a NUL character.
   * NOTE: Only allows one statement. Use `exec()` to run multiple statements at once (but without being able to bind values).
   * NOTE: Since this compiles a statement, you should store and reuse it (with `reset()` and `clearBindings()`) if you plan to run it later.
   *
   * @param sql The SQL statement. Use `?` (or `?1`, `:name`, `@name`, `$name`) for the values to bind.
   * @return An `SQLiteStatement` that can be executed later.
   */
  public function prepare(sql:String):SQLiteStatement
  {
    checkOpen();

    // sql.js passes the SQL to SQLite as a NUL-terminated string, so a NUL would silently end it early.
    if (sql.indexOf(String.fromCharCode(0)) >= 0)
    {
      throw new SQLiteException("SQL must not contain a NUL character", SQLiteResultCode.MISUSE);
    }

    var rawStatement:Null<RawSqlJsStatement> = prepareRaw(sql);
    if (rawStatement == null) throw new SQLiteException("No SQL statement to prepare", SQLiteResultCode.MISUSE);

    // sql.js ignores anything after the first statement. `getSQL()` returns exactly the text SQLite consumed,
    // so the rest must hold only whitespace, comments and semicolons.
    var consumed:String = rawStatement.getSQL();
    if (!StringTools.startsWith(sql, consumed))
    {
      rawStatement.free();
      throw new SQLiteException('Prepared SQL "$consumed" is not a prefix of the input', SQLiteResultCode.INTERNAL);
    }
    var rest:String = sql.substr(consumed.length);

    var restStatement:Null<RawSqlJsStatement>;
    try
    {
      restStatement = prepareRaw(rest);
    }
    catch (e:SQLiteException)
    {
      // The rest can fail to compile on its own, for example when it uses a table the first statement creates.
      rawStatement.free();
      throw new SQLiteException('Only one statement can be prepared at a time, but found more: "$rest" (${e.message}). $USE_EXEC_HINT', SQLiteResultCode.MISUSE);
    }
    if (restStatement != null)
    {
      restStatement.free();
      rawStatement.free();
      throw new SQLiteException('Only one statement can be prepared at a time, but found more: "$rest". $USE_EXEC_HINT', SQLiteResultCode.MISUSE);
    }

    return new SQLiteStatement(this, rawStatement, SQLParameters.parse(consumed));
  }

  private static inline final USE_EXEC_HINT:String = "Use exec() to run several statements without parameters.";

  /**
   * Runs a script of one or more SQL statements in order, such as pragmas or schema creation.
   *
   * The script CANNOT have bound parameters, and rows returned by its statements are discarded.
   * Use `prepare()` to run a single statement that needs parameters or returns rows.
   *
   * If a statement fails, the script stops there.
   * The statements before it stay applied unless they are in a transaction that gets rolled back (see `SQLiteExecOptions.rollbackOnError`).
   *
   * @param sql The statements, separated by semicolons.
   * @param options See `SQLiteExecOptions`.
   * @throws SQLiteException `MISUSE` if the database is closed, or if `sql` is invalid (empty, only whitespace, contains a NUL character).
   *   Otherwise the error SQLite reports for the statement that failed.
   */
  public function exec(sql:String, ?options:SQLiteExecOptions):Void
  {
    checkOpen();
    if (StringTools.trim(sql) == "") throw new SQLiteException("No SQL statement to execute", SQLiteResultCode.MISUSE);
    // sql.js passes the SQL to SQLite as a NUL-terminated string, so a NUL would silently drop the rest of the script.
    if (sql.indexOf(String.fromCharCode(0)) >= 0)
    {
      throw new SQLiteException("SQL must not contain a NUL character", SQLiteResultCode.MISUSE);
    }

    var wasInTransaction:Bool = inTransaction();
    try
    {
      // `exec()` rather than `run()`: `run()` uses `sqlite3_exec`, and sql.js never frees the error message it returns.
      db.exec(sql);
    }
    catch (e:Exception)
    {
      // Read the error first, since the rollback replaces it.
      var error:SQLiteException = SQLiteException.fromJs(e);
      // Roll back a transaction the script started but didn't finish. A transaction the caller started is left alone.
      if ((options?.rollbackOnError ?? true) && !wasInTransaction) rollbackIfOpen();
      throw error;
    }
  }

  /**
   * Starts a transaction.
   * @see `commit()` or `rollback()` to end a transaction.
   * @see `transaction(fn)` for a callback that begins and commits a transaction for you.
   *
   * @param options See `SQLiteTransactionOptions`.
   * @throws SQLiteException `MISUSE` if the database is closed, or `ERROR` if a transaction is already open.
   */
  public function begin(?options:SQLiteTransactionOptions):Void
  {
    var mode:SQLiteTransactionMode = options?.mode ?? SQLiteTransactionMode.DEFERRED;
    exec('BEGIN $mode');
  }

  /**
   * Commits the open transaction.
   *
   * @throws SQLiteException `MISUSE` if the database is closed, `ERROR` if no transaction is open,
   *   or the error that stopped the commit. A failed commit keeps the transaction open.
   */
  public function commit():Void
  {
    exec("COMMIT");
  }

  /**
   * Rolls back the open transaction, undoing every change made in it.
   *
   * @throws SQLiteException `MISUSE` if the database is closed, or `ERROR` if no transaction is open.
   */
  public function rollback():Void
  {
    exec("ROLLBACK");
  }

  /**
   * Runs `fn` in a transaction.
   * Begins a transaction, then commits if it returns, and rolls back if it throws.
   *
   * Transaction calls can be nested safely thanks to savepoints!
   *
   * @param fn The work to do in the transaction.
   * @param options See `SQLiteTransactionOptions`. Ignored on nested transactions.
   * @return The value `fn` returns.
   * @throws Whatever `fn` throws, after the transaction is rolled back.
   *   `SQLiteException` with `MISUSE` if the database is closed or `fn` ended the transaction,
   *   or the error from starting or committing the transaction. A failed commit is rolled back.
   */
  public function transaction<T>(fn:() -> T, ?options:SQLiteTransactionOptions):T
  {
    checkOpen();
    if (inTransaction()) return savepoint(fn);

    begin(options);
    var result:T;
    try
    {
      result = fn();
    }
    catch (e:Exception)
    {
      rollbackIfOpen();
      throw e;
    }

    if (!inTransaction())
    {
      throw new SQLiteException("The transaction was ended inside transaction()", SQLiteResultCode.MISUSE);
    }
    try
    {
      commit();
    }
    catch (e:SQLiteException)
    {
      rollbackIfOpen();
      throw e;
    }
    return result;
  }

  /**
   * Runs `fn` inside a savepoint.
   */
  private function savepoint<T>(fn:() -> T):T
  {
    // We reuse the same static name because `RELEASE` and `ROLLBACK TO` operate on the last savepoint with that name.
    exec('SAVEPOINT $SAVEPOINT_NAME');
    var result:T;
    try
    {
      result = fn();
    }
    catch (e:Exception)
    {
      // If SQLite rolled back the whole transaction after the error, the savepoint is already gone.
      if (inTransaction()) execIgnoringErrors('ROLLBACK TO $SAVEPOINT_NAME; RELEASE $SAVEPOINT_NAME');
      throw e;
    }
    // Releasing a nested savepoint keeps its changes in the outer transaction.
    exec('RELEASE $SAVEPOINT_NAME');
    return result;
  }

  private static inline final SAVEPOINT_NAME:String = "hxsqljs_transaction";

  /**
   * Rolls back the open transaction, if there is one, after an error.
   * Some errors (such as `FULL`, `IOERR`, or a conflict with `OR ROLLBACK`) make SQLite roll back by itself,
   * and `ROLLBACK` with no transaction open would fail.
   * The result is ignored, because the error that caused the rollback is the one to report.
   */
  private function rollbackIfOpen():Void
  {
    if (inTransaction()) execIgnoringErrors("ROLLBACK");
  }

  private function execIgnoringErrors(sql:String):Void
  {
    try
    {
      db.exec(sql);
    }
    catch (e:Exception) {}
  }

  /**
   * @return The first statement in `sql`, or `null` if it holds only whitespace and comments.
   */
  private function prepareRaw(sql:String):Null<RawSqlJsStatement>
  {
    // The usual case for the text after a statement; skips the throw below.
    if (sql.length == 0) return null;
    try
    {
      return db.prepare(sql);
    }
    catch (e:Exception)
    {
      // sql.js throws this string instead of returning null.
      if (e.native == ("Nothing to prepare" : Any)) return null;
      throw SQLiteException.fromJs(e);
    }
  }

  /**
   * @return The rowid of the most recent successful INSERT, or 0 if there was none.
   */
  public function lastInsertRowId():Int64
  {
    checkOpen();

    // sql.js doesn't export `sqlite3_last_insert_rowid`. Running a SELECT doesn't change the value.
    return (cast queryValue("SELECT last_insert_rowid()") : RawBigInt).toInt64();
  }

  /**
   * @return How many rows the most recent INSERT, UPDATE or DELETE changed.
   */
  public function changes():Int64
  {
    checkOpen();
    return Int64.ofInt(db.getRowsModified());
  }

  /**
   * @return The number of rows changed by every `INSERT`, `UPDATE` and `DELETE` since the connection opened,
   *   where `changes()` counts only the most recent statement.
   * @throws SQLiteException `MISUSE` if the database is closed.
   */
  public function totalChanges():Int64
  {
    checkOpen();
    // sql.js doesn't export `sqlite3_total_changes64`. Running a SELECT doesn't change the value.
    return (cast queryValue("SELECT total_changes()") : RawBigInt).toInt64();
  }

  /**
   * @return Whether a transaction is open, from `begin()`, `transaction()` or a `BEGIN` statement.
   * @throws SQLiteException `MISUSE` if the database is closed.
   */
  public function inTransaction():Bool
  {
    checkOpen();
    // sql.js doesn't export `sqlite3_get_autocommit`. `VACUUM` checks for an open transaction before anything else,
    // and `INTO NULL` then makes it fail without doing anything, also when other statements are running.
    try
    {
      db.exec("VACUUM INTO NULL");
    }
    catch (e:Exception)
    {
      return SQLiteException.fromJs(e).message == "cannot VACUUM from within a transaction";
    }
    throw new SQLiteException("VACUUM INTO NULL succeeded", SQLiteResultCode.INTERNAL);
  }

  /**
   * @return Always an empty string, since databases here are in memory.
   *   In libsqlite3 (the hxcpp version of this library), the absolute path of the database file.
   * @throws SQLiteException `MISUSE` if the database is closed.
   */
  public function filename():String
  {
    checkOpen();
    return "";
  }

  /**
   * @return Whether the database rejects writes: `true` when opened with `SQLiteOpenOptions.readOnly`,
   *   unless SQL has since run `PRAGMA query_only = OFF`.
   * @throws SQLiteException `MISUSE` if the database is closed.
   */
  public function isReadOnly():Bool
  {
    checkOpen();
    // `readOnly` is implemented with this pragma.
    return (cast queryValue("PRAGMA query_only") : RawBigInt).toInt64() != 0;
  }

  /**
   * @return The first column of the first row of `sql`, with INTEGER as a `RawBigInt`.
   */
  private function queryValue(sql:String):RawSqlJsValue
  {
    try
    {
      return db.exec(sql, null, {useBigInt: true})[0].values[0][0];
    }
    catch (e:Exception)
    {
      throw SQLiteException.fromJs(e);
    }
  }

  /**
   * Saves the database.
   * Fails with `ERROR` while a write transaction is open.
   * @return The database as an SQLite database file, which `SQLite.openFromBytes()` can open.
   */
  public function toBytes():Bytes
  {
    checkOpen();

    var file:Uint8Array;
    try
    {
      file = db.export();
    }
    catch (e:Exception)
    {
      throw SQLiteException.fromJs(e);
    }
    // `export()` may return a view into a larger buffer, so copy exactly its bytes.
    return Bytes.ofData(file.slice().buffer);
  }

  private function checkOpen():Void
  {
    if (closed) throw new SQLiteException("Database is closed", SQLiteResultCode.MISUSE);
  }
}

/**
 * Options for `SQLiteDatabase.exec()`.
 */
typedef SQLiteExecOptions =
{
  /**
   * If `true` and a statement fails while a transaction the script started is still open
   * (such as between its `BEGIN` and `COMMIT`), that transaction is rolled back.
   * A transaction that was already open when `exec()` was called is never rolled back.
   * If `false`, the transaction stays open, and the caller must `COMMIT` or `ROLLBACK` it.
   *
   * @default `true`
   */
  var ?rollbackOnError:Bool;
}

/**
 * Options for `SQLiteDatabase.begin()` and `SQLiteDatabase.transaction()`.
 */
typedef SQLiteTransactionOptions =
{
  /**
   * How the transaction takes its locks. See `SQLiteTransactionMode`.
   *
   * @default `DEFERRED`
   */
  var ?mode:SQLiteTransactionMode;
}
#end
