package cases;

import haxe.Int64;
import haxe.PosInfos;
import sqlite.SQLite;
import sqlite.SQLiteException;
import sqlite.SQLiteResultCode;
import utest.Assert;
import utest.Test;

/**
 * `inTransaction()`, `totalChanges()`, `filename()`, `isReadOnly()`, and `SQLite.version`.
 */
class TestIntrospection extends Test
{
  function testInTransactionAfterBeginAndCommit()
  {
    var db = SQLite.open();
    Assert.isFalse(db.inTransaction());
    db.begin();
    Assert.isTrue(db.inTransaction());
    db.commit();
    Assert.isFalse(db.inTransaction());
    db.close();
  }

  function testInTransactionAfterRollback()
  {
    var db = SQLite.open();
    db.begin();
    Assert.isTrue(db.inTransaction());
    db.rollback();
    Assert.isFalse(db.inTransaction());
    db.close();
  }

  function testInTransactionInsideTransaction()
  {
    var db = SQLite.open();
    var inside = db.transaction(() -> db.inTransaction());
    Assert.isTrue(inside);
    Assert.isFalse(db.inTransaction());
    db.close();
  }

  // inTransaction() runs `VACUUM INTO NULL` and checks its error, since sql.js doesn't export sqlite3_get_autocommit.

  function testInTransactionFromPreparedBegin()
  {
    var db = SQLite.open();
    db.prepare("BEGIN").executeStatement();
    Assert.isTrue(db.inTransaction());
    db.prepare("COMMIT").executeStatement();
    Assert.isFalse(db.inTransaction());
    db.close();
  }

  function testInTransactionReadOnly()
  {
    var db = SQLite.openFromBytes(makeBytes(), {
      readOnly: true
    });
    Assert.isFalse(db.inTransaction());
    db.begin();
    Assert.isTrue(db.inTransaction());
    db.commit();
    db.close();
  }

  function testInTransactionWhileStatementRuns()
  {
    var db = SQLite.open();
    db.exec("CREATE TABLE t (x INTEGER); INSERT INTO t (x) VALUES (1), (2), (3)");
    var rows = db.prepare("SELECT x FROM t").executeQuery();
    rows.next();
    Assert.isFalse(db.inTransaction());
    db.begin();
    Assert.isTrue(db.inTransaction());
    db.commit();
    // The running statement is unaffected.
    Assert.equals(2, rows.next().x);
    db.close();
  }

  function testInTransactionKeepsCounters()
  {
    var db = SQLite.open();
    db.exec("CREATE TABLE t (x INTEGER)");
    db.begin();
    db.exec("INSERT INTO t (x) VALUES (1), (2)");
    db.inTransaction();
    Assert.equals("2", Int64.toStr(db.changes()));
    Assert.equals("2", Int64.toStr(db.totalChanges()));
    Assert.equals("2", Int64.toStr(db.lastInsertRowId()));
    // The failed VACUUM doesn't end the transaction.
    db.rollback();
    Assert.equals(0, db.prepare("SELECT COUNT(*) AS n FROM t").executeQuery().next().n);
    db.close();
  }

  function testTotalChangesAddsUp()
  {
    var db = SQLite.open();
    db.exec("CREATE TABLE t (x INTEGER)");
    Assert.equals("0", Int64.toStr(db.totalChanges()));
    db.exec("INSERT INTO t (x) VALUES (1), (2), (3)");
    db.exec("INSERT INTO t (x) VALUES (4)");
    db.exec("UPDATE t SET x = x + 1 WHERE x < 3");
    Assert.equals("2", Int64.toStr(db.changes()));
    Assert.equals("6", Int64.toStr(db.totalChanges()));
    db.close();
  }

  // Databases are always in memory here, so there is no file name.

  function testFilenameOfMemory()
  {
    var db = SQLite.open();
    Assert.equals("", db.filename());
    db.close();
  }

  function testFilenameOfBytes()
  {
    var db = SQLite.openFromBytes(makeBytes());
    Assert.equals("", db.filename());
    db.close();
  }

  function testIsReadOnlyWritable()
  {
    var db = SQLite.open();
    Assert.isFalse(db.isReadOnly());
    db.close();

    var bytes = SQLite.openFromBytes(makeBytes());
    Assert.isFalse(bytes.isReadOnly());
    bytes.close();
  }

  function testIsReadOnlyBytes()
  {
    var db = SQLite.openFromBytes(makeBytes(), {
      readOnly: true
    });
    Assert.isTrue(db.isReadOnly());
    db.close();
  }

  function testIsReadOnlyFollowsQueryOnly()
  {
    // readOnly is `PRAGMA query_only`, which SQL can change.
    var db = SQLite.openFromBytes(makeBytes(), {
      readOnly: true
    });
    db.exec("PRAGMA query_only = OFF");
    Assert.isFalse(db.isReadOnly());
    db.exec("PRAGMA query_only = ON");
    Assert.isTrue(db.isReadOnly());
    db.close();
  }

  function testVersionMatchesVersionNumber()
  {
    var parts = SQLite.version.split(".");
    Assert.equals(3, parts.length);
    var number = Std.parseInt(parts[0]) * 1000000 + Std.parseInt(parts[1]) * 1000 + Std.parseInt(parts[2]);
    Assert.equals(SQLite.versionNumber, number);
  }

  function testVersionMatchesSql()
  {
    var db = SQLite.open();
    Assert.equals(SQLite.version, db.prepare("SELECT sqlite_version() AS v").executeQuery().next().v);
    db.close();
  }

  function testUseAfterCloseThrows()
  {
    var db = SQLite.open();
    db.close();
    assertMisuse(() -> db.inTransaction());
    assertMisuse(() -> db.totalChanges());
    assertMisuse(() -> db.filename());
    assertMisuse(() -> db.isReadOnly());
  }

  static function makeBytes():haxe.io.Bytes
  {
    var source = SQLite.open();
    source.exec("CREATE TABLE t (x INTEGER); INSERT INTO t (x) VALUES (1);");
    var bytes = source.toBytes();
    source.close();
    return bytes;
  }

  static function assertMisuse(action:() -> Void, ?pos:PosInfos):Void
  {
    try
    {
      action();
    }
    catch (e:SQLiteException)
    {
      Assert.equals(SQLiteResultCode.MISUSE, e.code, pos);
      return;
    }
    Assert.fail("Expected an SQLiteException", pos);
  }
}
