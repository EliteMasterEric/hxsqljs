package cases;

import sqlite.SQLite;
import utest.Assert;
import utest.Test;

/**
 * Non-ASCII text survives the trip through SQL, bound values, column names and saved databases.
 * JS strings are UTF-16, and sql.js converts them to UTF-8 for SQLite.
 */
class TestUnicode extends Test
{
  static inline final TEXT = "héllo ✓ 日本語 😀";

  function testBoundTextRoundTrip()
  {
    var db = SQLite.open();
    var row = db.prepare("SELECT ? AS v, length(?) AS chars").bindString(1, TEXT).bindString(2, TEXT).executeQuery().next();
    Assert.equals(TEXT, row.v);
    // SQLite counts characters, so this checks the UTF-8 it received, not just the round trip.
    Assert.equals(13, row.chars);
    db.close();
  }

  function testTextInSql()
  {
    var db = SQLite.open();
    var row = db.prepare('SELECT \'$TEXT\' AS v').executeQuery().next();
    Assert.equals(TEXT, row.v);
    db.close();
  }

  function testColumnName()
  {
    var db = SQLite.open();
    var row = db.prepare('SELECT 1 AS "naïve ✓"').executeQuery().next();
    Assert.equals(1, Reflect.field(row, "naïve ✓"));
    db.close();
  }

  function testSavedDatabase()
  {
    var db = SQLite.open();
    db.prepare("CREATE TABLE t (v TEXT)").executeStatement();
    db.prepare("INSERT INTO t (v) VALUES (?)").bindString(1, TEXT).executeStatement();
    var bytes = db.toBytes();
    db.close();

    var reopened = SQLite.openFromBytes(bytes);
    Assert.equals(TEXT, reopened.prepare("SELECT v FROM t").executeQuery().next().v);
    reopened.close();
  }
}
