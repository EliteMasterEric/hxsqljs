package sqlite._internal;

#if js
import js.lib.Promise;
import js.lib.Uint8Array;

/**
 * Options for `initSqlJs`. sql.js passes this object to Emscripten as its `Module`.
 */
typedef RawSqlJsConfig =
{
  /**
   * Defaults to `true`, which registers sql.js's legacy extension functions (such as `sqrt`), which log a
   * deprecation warning when called. `false` uses SQLite's built-in versions instead.
   */
  var ?useOldExtensionFunctions:Bool;
}

/**
 * Entry point of the vendored sql.js (`lib/sql-wasm-inline.js`), which runs SQLite 3.54.1 compiled to WebAssembly.
 * @see https://sql.js.org/documentation/
 */
class RawSqlJs
{
  /**
   * sql.js's `initSqlJs(config)`: compiles the WebAssembly and resolves to the module.
   * Every call returns the promise of the first call, so `config` only applies the first time.
   */
  public static final initSqlJs:(?config:RawSqlJsConfig) -> Promise<RawSqlJsModule> = SqlJsBundle.load();

  /**
   * `new SQL.Database(data)`: opens a database in memory.
   * @param sql The loaded module.
   * @param data An SQLite database file to start from. Without it, the database starts empty.
   * @return The open database.
   */
  public static function newDatabase(sql:RawSqlJsModule, ?data:Uint8Array):RawSqlJsDatabase
  {
    return js.Syntax.construct(sql.Database, data);
  }
}
#end
