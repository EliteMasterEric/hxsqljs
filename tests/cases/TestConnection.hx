package cases;

import haxe.Int64;
import sqlite.SQLite;
import utest.Assert;
import utest.Test;

/**
 * Opening and closing in-memory databases.
 */
class TestConnection extends Test
{
  function testOpenIsEmpty()
  {
    var db = SQLite.open();
    var row:Dynamic = db.prepare("SELECT count(*) AS n FROM sqlite_master").executeQuery().next();
    Assert.equals(0, row.n);
    db.close();
  }

  // Each database has its own memory, so one never sees another's tables.

  function testDatabasesAreIndependent()
  {
    var first = SQLite.open();
    var second = SQLite.open();
    first.prepare("CREATE TABLE t (name TEXT)").executeStatement();

    var row:Dynamic = second.prepare("SELECT count(*) AS n FROM sqlite_master").executeQuery().next();
    Assert.equals(0, row.n);
    first.close();
    second.close();
  }

  function testLastInsertRowIdIncreases()
  {
    var db = SQLite.open();
    db.prepare("CREATE TABLE t (id INTEGER PRIMARY KEY, x INTEGER)").executeStatement();
    db.prepare("INSERT INTO t (x) VALUES (1)").executeStatement();
    Assert.equals("1", Int64.toStr(db.lastInsertRowId()));
    db.prepare("INSERT INTO t (x) VALUES (2)").executeStatement();
    Assert.equals("2", Int64.toStr(db.lastInsertRowId()));
    db.close();
  }

  function testCloseFinalizesOpenStatements()
  {
    var db = SQLite.open();
    var stmt = db.prepare("SELECT 1");
    db.close();
    Assert.raises(() -> stmt.executeQuery(), haxe.Exception);
  }
}
