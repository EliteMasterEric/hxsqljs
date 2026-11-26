package cases;

import haxe.Int64;
import haxe.PosInfos;
import haxe.io.Bytes;
import sqlite.SQLite;
import sqlite.SQLiteDatabase;
import sqlite.SQLiteException;
import sqlite.SQLiteResultCode;
import utest.Assert;
import utest.Test;

/**
 * `SQLiteDatabase.toBytes()` exports a database, and `SQLite.openFromBytes()` loads one into memory.
 */
class TestSerialize extends Test
{
  function testRoundTrip()
  {
    var source = createSample();
    var bytes = source.toBytes();
    source.close();

    var db = SQLite.openFromBytes(bytes);
    assertSample(db);
    db.close();
  }

  // Writes grow the database past its original size, without changing the bytes it was loaded from.

  function testWritesGrow()
  {
    var source = createSample();
    var bytes = source.toBytes();
    source.close();
    var original = bytes.sub(0, bytes.length);

    var db = SQLite.openFromBytes(bytes);
    var large = Bytes.alloc(64 * 1024);
    large.fill(0, large.length, 0x42);
    db.prepare("INSERT INTO t (id, name, data) VALUES (2, 'large', ?)").bindBytes(1, large).executeStatement();

    var grown = db.toBytes();
    // The original is much smaller than the blob, so this proves it grew past its buffer.
    Assert.isTrue(bytes.length < large.length);
    Assert.isTrue(grown.length > large.length);
    Assert.equals(0, bytes.compare(original));

    var row:Dynamic = db.prepare("SELECT data FROM t WHERE id = 2").executeQuery().next();
    Assert.equals(0, large.compare(row.data));
    db.close();

    // The export holds the new row too.
    var reloaded = SQLite.openFromBytes(grown);
    var count:Dynamic = reloaded.prepare("SELECT count(*) AS n FROM t").executeQuery().next();
    Assert.equals(2, count.n);
    reloaded.close();
  }

  function testReadOnly()
  {
    var source = createSample();
    var bytes = source.toBytes();
    source.close();

    var db = SQLite.openFromBytes(bytes, {readOnly: true});
    assertSample(db);
    var e = catchError(() -> db.prepare("INSERT INTO t (id) VALUES (2)").executeStatement());
    assertCodes(e, SQLiteResultCode.READONLY, SQLiteExtendedResultCode.READONLY);
    var create = catchError(() -> db.prepare("CREATE TABLE other (x)").executeStatement());
    assertCodes(create, SQLiteResultCode.READONLY, SQLiteExtendedResultCode.READONLY);
    // Exporting only reads.
    Assert.equals(0, bytes.compare(db.toBytes()));
    db.close();
  }

  function testReadOnlyFalseIsWritable()
  {
    var source = createSample();
    var bytes = source.toBytes();
    source.close();

    var writableOptions:Array<Null<SQLiteOpenOptions>> = [null, {}, {readOnly: false}, {createIfMissing: true}];
    for (options in writableOptions)
    {
      var db = SQLite.openFromBytes(bytes, options);
      db.prepare("INSERT INTO t (id) VALUES (2)").executeStatement();
      Assert.equals("1", Int64.toStr(db.changes()));
      db.close();
    }
  }

  // `readOnly` uses `PRAGMA query_only`, which SQL can turn off again. This is documented on `SQLiteOpenOptions`.

  function testReadOnlyCanBeTurnedOffBySql()
  {
    var source = createSample();
    var bytes = source.toBytes();
    source.close();

    var db = SQLite.openFromBytes(bytes, {readOnly: true});
    db.prepare("PRAGMA query_only = OFF").executeStatement();
    db.prepare("INSERT INTO t (id) VALUES (2)").executeStatement();
    Assert.equals("1", Int64.toStr(db.changes()));
    db.close();
  }

  // sql.js copies the database with the backup API, which can't run during a write transaction.

  function testToBytesDuringWriteTransaction()
  {
    var db = createSample();
    db.prepare("BEGIN").executeStatement();
    db.prepare("INSERT INTO t (id) VALUES (2)").executeStatement();
    assertCodes(catchError(() -> db.toBytes()), SQLiteResultCode.ERROR, SQLiteExtendedResultCode.ERROR);

    db.prepare("COMMIT").executeStatement();
    var reloaded = SQLite.openFromBytes(db.toBytes());
    var count:Dynamic = reloaded.prepare("SELECT count(*) AS n FROM t").executeQuery().next();
    Assert.equals(2, count.n);
    reloaded.close();
    db.close();
  }

  // SQLite doesn't check the content when loading it, only when a statement first reads the schema.

  function testInvalidBytes()
  {
    var garbage = Bytes.alloc(4096);
    // `Int32` wraps on overflow on every target; a plain `Int` doesn't on JS.
    var seed:haxe.Int32 = 12345;
    for (i in 0...garbage.length)
    {
      seed = seed * 1103515245 + 12345;
      garbage.set(i, (seed >> 16) & 0xFF);
    }

    var db = SQLite.openFromBytes(garbage);
    var e = catchError(() -> db.prepare("SELECT * FROM sqlite_master"));
    assertCodes(e, SQLiteResultCode.NOTADB, SQLiteExtendedResultCode.NOTADB);
    db.close();
  }

  // Empty bytes give an empty database. sql.js exports it as a valid database file of one empty page, not as
  // empty bytes like `sqlite3_serialize`, because it copies through the backup API.

  function testEmptyBytes()
  {
    var db = SQLite.openFromBytes(Bytes.alloc(0));
    var empty = SQLite.openFromBytes(db.toBytes());
    var tables:Dynamic = empty.prepare("SELECT count(*) AS n FROM sqlite_master").executeQuery().next();
    Assert.equals(0, tables.n);
    empty.close();

    db.prepare("CREATE TABLE t (v TEXT)").executeStatement();
    db.prepare("INSERT INTO t (v) VALUES ('x')").executeStatement();
    var row:Dynamic = db.prepare("SELECT v FROM t").executeQuery().next();
    Assert.equals("x", row.v);
    Assert.isTrue(db.toBytes().length > 0);
    db.close();
  }

  function testNullBytes()
  {
    var e = catchError(() -> SQLite.openFromBytes(null));
    assertCodes(e, SQLiteResultCode.MISUSE, SQLiteExtendedResultCode.MISUSE);
  }

  // The database holds its own copy, so changing the source afterwards does nothing.

  function testSourceCopied()
  {
    var source = createSample();
    var bytes = source.toBytes();
    source.close();

    var db = SQLite.openFromBytes(bytes);
    bytes.fill(0, bytes.length, 0);
    assertSample(db);
    db.close();
  }

  function testToBytesAfterClose()
  {
    var db = SQLite.open();
    db.close();
    var e = catchError(() -> db.toBytes());
    assertCodes(e, SQLiteResultCode.MISUSE, SQLiteExtendedResultCode.MISUSE);
  }

  static final SAMPLE_BIG:Int64 = Int64.make(0x12345678, 0x9abcdef0);

  static function sampleBlob():Bytes
  {
    var blob = Bytes.alloc(4);
    blob.set(0, 0);
    blob.set(1, 1);
    blob.set(2, 0xFE);
    blob.set(3, 0xFF);
    return blob;
  }

  /**
   * Creates a table with one row holding TEXT, BLOB, a 64-bit INTEGER and NULL.
   */
  static function createSample():SQLiteDatabase
  {
    var db = SQLite.open();
    db.prepare("CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT, data BLOB, big INTEGER, missing TEXT)").executeStatement();
    db
      .prepare("INSERT INTO t (id, name, data, big, missing) VALUES (1, ?, ?, ?, NULL)")
      .bindString(1, "héllo")
      .bindBytes(2, sampleBlob())
      .bindInt64(3, SAMPLE_BIG)
      .executeStatement();
    return db;
  }

  static function assertSample(db:SQLiteDatabase, ?pos:PosInfos):Void
  {
    var rows = db.prepare("SELECT * FROM t WHERE id = 1").executeQuery();
    Assert.isTrue(rows.hasNext(), pos);
    var row:Dynamic = rows.next();
    Assert.equals("héllo", row.name, pos);
    Assert.equals(0, sampleBlob().compare(row.data), pos);
    Assert.isTrue(SAMPLE_BIG == (row.big : Int64), pos);
    Assert.isTrue(Reflect.hasField(row, "missing"), pos);
    Assert.isNull(row.missing, pos);
  }

  static function catchError(action:() -> Void, ?pos:PosInfos):Null<SQLiteException>
  {
    try
    {
      action();
    }
    catch (e:SQLiteException)
    {
      return e;
    }
    Assert.fail("Expected an SQLiteException", pos);
    return null;
  }

  static function assertCodes(e:Null<SQLiteException>,
    code:SQLiteResultCode,
    extendedCode:SQLiteExtendedResultCode,
    ?pos:PosInfos):Void
  {
    if (e == null) return;
    Assert.equals(code, e.code, pos);
    Assert.equals(extendedCode, e.extendedCode, pos);
  }
}
