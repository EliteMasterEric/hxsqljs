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
   * Compiles one SQL statement.
   * Throws `MISUSE` if `sql` contains no statement, more than one, or a NUL character.
   * @param sql The SQL statement. Use `?` (or `?1`, `?2`, ...) for the values to bind.
   * @return The prepared statement.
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
      throw new SQLiteException('Only one statement can be prepared at a time, but found more: "$rest" (${e.message})', SQLiteResultCode.MISUSE);
    }
    if (restStatement != null)
    {
      restStatement.free();
      rawStatement.free();
      throw new SQLiteException('Only one statement can be prepared at a time, but found more: "$rest"', SQLiteResultCode.MISUSE);
    }

    return new SQLiteStatement(this, rawStatement);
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
    try
    {
      var rowId:RawBigInt = cast db.exec("SELECT last_insert_rowid()", null, {useBigInt: true})[0].values[0][0];
      return rowId.toInt64();
    }
    catch (e:Exception)
    {
      throw SQLiteException.fromJs(e);
    }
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
#end
