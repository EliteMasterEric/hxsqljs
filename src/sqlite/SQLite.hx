package sqlite;

#if js
import haxe.Exception;
import haxe.io.Bytes;
import js.lib.Promise;
import js.lib.Uint8Array;
import sqlite._internal.RawSqlJs;
import sqlite._internal.RawSqlJsDatabase;
import sqlite._internal.RawSqlJsModule;

/**
 * Entry point. Call `SQLite.init()` and wait for it to resolve, then `SQLite.open()` or `SQLite.openFromBytes(bytes)`
 * to get a database to perform queries on.
 *
 * Databases live in memory: nothing is read from or written to files.
 * Load one with `openFromBytes()` and save it with `SQLiteDatabase.toBytes()`.
 */
class SQLite
{
  /**
   * The loaded sql.js module, set once `init()` resolves.
   */
  private static var module:Null<RawSqlJsModule> = null;

  /**
   * The version of the SQLite library compiled into sql.js, such as `"3.54.1"`. `init()` must have resolved first.
   */
  public static var version(get, never):String;

  /**
   * The SQLite library version as one number: `major * 1000000 + minor * 1000 + patch`, such as `3054001`.
   * `init()` must have resolved first.
   */
  public static var versionNumber(get, never):Int;

  /**
   * Set with `module`, since sql.js doesn't export `sqlite3_libversion`.
   */
  private static var loadedVersion:Null<String> = null;

  static function get_version():String
  {
    checkLoaded();
    return loadedVersion;
  }

  static function get_versionNumber():Int
  {
    var parts:Array<Int> = [for (part in version.split(".")) Std.parseInt(part)];
    return parts[0] * 1000000 + parts[1] * 1000 + parts[2];
  }

  /**
   * Loads SQLite (compiles its WebAssembly). The promise must resolve before `open()` or `openFromBytes()` is called.
   * Calling it again is cheap: the module is only loaded once.
   * @return A promise that resolves once SQLite is ready, or rejects if the WebAssembly fails to load.
   */
  public static function init():Promise<Void>
  {
    // `false` uses SQLite's built-in math and string functions rather than sql.js's deprecated replacements.
    return RawSqlJs.initSqlJs({useOldExtensionFunctions: false}).then(function(loaded:RawSqlJsModule):Void {
      var db:RawSqlJsDatabase = RawSqlJs.newDatabase(loaded, null);
      try
      {
        loadedVersion = cast db.exec("SELECT sqlite_version()")[0].values[0][0];
      }
      catch (e:Exception)
      {
        db.close();
        throw SQLiteException.fromJs(e);
      }
      db.close();
      module = loaded;
    });
  }

  /**
   * Opens a new, empty database in memory. `init()` must have resolved first.
   * @return The open database.
   */
  public static function open():SQLiteDatabase
  {
    return openRaw(null, false);
  }

  /**
   * Opens a database in memory, starting from the contents of an SQLite database file. `init()` must have resolved first.
   * The bytes are copied, so later changes to `bytes` don't affect the database.
   * Invalid data is only detected by the first query, which throws `NOTADB`.
   * @param bytes The database file, such as one from `SQLiteDatabase.toBytes()`.
   * @param options See `SQLiteOpenOptions`.
   * @return The open database.
   * @throws SQLiteException `MISUSE` if `bytes` is null.
   */
  public static function openFromBytes(bytes:Bytes, ?options:SQLiteOpenOptions):SQLiteDatabase
  {
    if (bytes == null) throw new SQLiteException("Database bytes must not be null", SQLiteResultCode.MISUSE);
    return openRaw(new Uint8Array(bytes.getData(), 0, bytes.length), options?.readOnly ?? false);
  }

  private static function checkLoaded():Void
  {
    if (module == null)
    {
      throw new SQLiteException("SQLite is not loaded: call SQLite.init() and wait for it to resolve first", SQLiteResultCode.MISUSE);
    }
  }

  private static function openRaw(data:Null<Uint8Array>, readOnly:Bool):SQLiteDatabase
  {
    checkLoaded();

    var db:Null<RawSqlJsDatabase> = null;
    try
    {
      db = RawSqlJs.newDatabase(module, data);
      // sql.js always opens read-write. With `query_only`, SQLite rejects writes with `READONLY`.
      if (readOnly) db.run("PRAGMA query_only = ON");
    }
    catch (e:Exception)
    {
      if (db != null) db.close();
      throw SQLiteException.fromJs(e);
    }
    return new SQLiteDatabase(db);
  }
}

/**
 * Options for `SQLite.openFromBytes()`. The same type as libsqlite3's (the hxcpp version of this library), so options
 * written for it compile here.
 */
typedef SQLiteOpenOptions =
{
  /**
   * If `true`, statements that write to the database throw `READONLY`.
   * This runs `PRAGMA query_only = ON`, so SQL that runs `PRAGMA query_only = OFF` can turn writes back on.
   *
   * @default `false`
   */
  var ?readOnly:Bool;

  /**
   * Ignored: databases here are always in memory, so there is no file to create.
   * In libsqlite3, `SQLite.open(path)` uses it to decide whether a missing file is created.
   */
  var ?createIfMissing:Bool;
}
#end
