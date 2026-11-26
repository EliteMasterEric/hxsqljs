<a href="https://github.com/EliteMasterEric/hxsqljs/actions/workflows/windows.yaml"><img src="https://github.com/EliteMasterEric/hxsqljs/actions/workflows/windows.yaml/badge.svg">
<a href="https://github.com/EliteMasterEric/hxsqljs/actions/workflows/ubuntu.yaml"><img src="https://github.com/EliteMasterEric/hxsqljs/actions/workflows/ubuntu.yaml/badge.svg">
<a href="https://github.com/EliteMasterEric/hxsqljs/actions/workflows/mac.yaml"><img src="https://github.com/EliteMasterEric/hxsqljs/actions/workflows/mac.yaml/badge.svg">

# hxsqljs

Haxe bindings for [sql.js](https://github.com/sql-js/sql.js): SQLite compiled to WebAssembly, for web (HTML5) JavaScript targets. The WebAssembly is embedded in the library, so there is nothing to install or host.

Originally based on code by [Stellation7](https://github.com/davidgiven/stellation/blob/stellation7/src/runtime/cpp/Sqlite.hx) and [Ian Harrigan](https://github.com/core-haxe/libsqlite3).

## Targets

This library is intended only for web targets. For Node.js builds, use externs for Node's built-in SQLite module ([`node:sqlite`](https://nodejs.org/api/sqlite.html)) instead: it reads and writes database files directly and doesn't need WebAssembly.

## Usage

Add `-lib hxsqljs` to your build.

Call `SQLite.init()` once, and wait for its promise to resolve before calling `SQLite.open()` or `SQLite.openFromBytes()`.

```haxe
import sqlite.SQLite;

class Main
{
  static function main()
  {
    // You have to call this first to load the library (asynchronously) or it will throw an error.
    SQLite.init().then(_ -> run());
  }

  static function run()
  {
    var db = SQLite.open();

    db.prepare("CREATE TABLE IF NOT EXISTS Person (id INTEGER PRIMARY KEY, name TEXT, age INTEGER)").executeStatement();

    // Bind values into prepared statements to avoid SQL injection.
    db.prepare("INSERT INTO Person (name, age) VALUES (?, ?)")
      .bindString(1, "Alice")
      .bindInt(2, 30)
      .executeStatement();
    trace('Inserted row ${haxe.Int64.toStr(db.lastInsertRowId())}');

    // executeQuery() returns an Iterator<Dynamic>
    var query = db.prepare("SELECT name, age FROM Person WHERE age >= ?").bindInt(1, 18);
    for (row in query.executeQuery())
    {
      trace('${row.name} is ${row.age}');
    }

    // Save the database, for example to IndexedDB, and open it again later with SQLite.openFromBytes(bytes).
    var bytes:haxe.io.Bytes = db.toBytes();

    db.close();
  }
}
```

## Opening and saving

Databases live in memory; the library never reads or writes files. The only ways in and out are:

- `SQLite.openFromBytes(bytes, ?options)`: opens a copy of an SQLite database file. `SQLite.open()` opens an empty database.
  Pass `{readOnly: true}` to make writes throw `READONLY`. This uses `PRAGMA query_only`, so SQL that runs `PRAGMA query_only = OFF` can turn writes back on.
- `SQLiteDatabase.toBytes()`: returns the database as an SQLite database file. It fails while a write transaction is open.

Storing those bytes (IndexedDB, a download, a server) is up to you.

Column values map to Haxe types:

- `INTEGER`: `Int` (or `haxe.Int64` when the value does not fit)
- `REAL`: `Float`
- `TEXT`: `String`
- `BLOB`: `haxe.io.Bytes`
- `NULL`: `null`

Errors are thrown as `sqlite.SQLiteException`, which carries SQLite's result code.

## Known differences from native SQLite

- `bindFloat` with a whole number (such as `2.0`) binds an INTEGER, because sql.js binds every whole JavaScript number that way. A column declared `REAL` converts it back to REAL. In other columns it is stored and read back as an integer: `typeof()` gives `'integer'` and `executeQuery()` returns an `Int`.
- 64-bit integers are passed through JavaScript `BigInt`, so the browser must support it (all current browsers do).