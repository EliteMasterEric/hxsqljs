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

## Binding values

Parameters can also be named (`:name`, `@name` or `$name`) and bound by name, with the prefix included. A name used more than once is bound everywhere it appears.

```haxe
db.prepare("INSERT INTO Person (name, age) VALUES (:name, :age)")
  .bindStringByName(":name", "Bob")
  .bindIntByName(":age", 25)
  .executeStatement();
```

`bind()`, `bindByName()` and `bindAll()` pick the bind from the value's runtime type (`Int`, `haxe.Int64`, `Float`, `Bool` as `1`/`0`, `String`, `Bytes` or `null`). `bindAll()` takes one value for each parameter, in order, and throws `RANGE` if the count doesn't match.

```haxe
db.prepare("INSERT INTO Person (name, age) VALUES (?, ?)").bindAll(["Carol", 41]).executeStatement();
```

`bindAllByName()` does the same by name, and also needs one value for each parameter:

```haxe
db.prepare("INSERT INTO Person (name, age) VALUES (:name, :age)").bindAllByName([":name" => "Dan", ":age" => 52]).executeStatement();
```

`bindObject()` binds from the fields of an anonymous structure, matching each field to the parameter with that name and any prefix:

```haxe
var insert = db.prepare("INSERT INTO Person (name, age) VALUES (:name, :age)");
for (person in people)
{
  insert.reset().bindObject(person).executeStatement(); // {name: "Eve", age: 33}
}
```

The bulk binds check every value before binding any, so an error leaves the earlier bindings in place. After a statement has been executed, call `reset()` before binding new values.

`bindJson()` and `bindJsonByName()` bind a value as JSON text, through `haxe.Json.stringify`, for use with SQLite's JSON functions. Bound text isn't marked as JSON, so wrap the parameter in `json()` when you pass it into another JSON function. For JSON text you already have, use `bindString()`, since `bindJson()` would encode it again as a string.

```haxe
db.prepare("INSERT INTO Event (data) VALUES (json_object('tags', json(?)))").bindJson(1, ["a", "b"]).executeStatement();
```

## Scripts and transactions

`prepare()` takes exactly one statement. To run a script of several statements with no parameters, such as pragmas or schema setup, use `exec()`. Rows that the script returns are discarded.

```haxe
db.exec("BEGIN; CREATE TABLE A (x INTEGER); CREATE TABLE B (y INTEGER); PRAGMA user_version = 1; COMMIT;");
```

If a statement fails, the script stops there, and `exec()` rolls back any transaction that the script opened and didn't finish. Pass `{rollbackOnError: false}` to leave that transaction open.

`transaction()` runs a function in a transaction. It commits when the function returns, and rolls back and rethrows when it throws. It returns the function's result.

```haxe
var eventId = db.transaction(() ->
{
  db.prepare("INSERT INTO Event (name) VALUES (?)").bindString(1, "screenshot").executeStatement();
  db.prepare("UPDATE Session SET lastSeen = ?").bindInt(1, 1234).executeStatement();
  return db.lastInsertRowId();
});
```

A `transaction()` call inside another one, or after `begin()`, uses a savepoint, so a failure undoes only its own work. For manual control, use `begin()`, `commit()` and `rollback()`. `begin()` and `transaction()` take an optional `{mode: SQLiteTransactionMode.IMMEDIATE}`, though with one connection per database the modes behave the same here.

## Connection info

```haxe
SQLite.version; // "3.54.1", once SQLite.init() has resolved
SQLite.versionNumber; // 3054001

db.isReadOnly(); // true when opened with {readOnly: true}, until SQL runs PRAGMA query_only = OFF
db.inTransaction(); // true between begin() and commit()/rollback(), and inside transaction()
db.changes(); // rows changed by the last statement
db.totalChanges(); // rows changed since the connection opened
db.filename(); // always "": databases are in memory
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

Rows are keyed by column name, so `executeQuery()` throws `MISUSE` if two result columns share a name, such as `SELECT * FROM Person JOIN Icon` when both tables have an `iconId`. Give the columns distinct names with `AS`, or select only the columns you need.

Errors are thrown as `sqlite.SQLiteException`, which carries SQLite's result code.

## Known differences from native SQLite

- `bindFloat` (and `bind()`, `bindAll()` and the other runtime-typed binds) with a whole number (such as `2.0`) binds an INTEGER, because sql.js binds every whole JavaScript number that way. A column declared `REAL` converts it back to REAL. In other columns it is stored and read back as an integer: `typeof()` gives `'integer'` and `executeQuery()` returns an `Int`.
- 64-bit integers are passed through JavaScript `BigInt`, so the browser must support it (all current browsers do).