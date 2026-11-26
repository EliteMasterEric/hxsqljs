package regression;

import haxe.Exception;
import haxe.Timer;
import sqlite.SQLite;
import sqlite.SQLiteDatabase;
import sqlite._internal.RawSqlJsDatabase;
import sqlite._internal.RawSqlJsStatement;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
 * A database or statement dropped without `close()` must be closed once it is garbage collected, through the
 * wrapper's `FinalizationRegistry`.
 *
 * Each test keeps only the raw sql.js object, which doesn't reference the wrapper, and checks that it was closed.
 * Collection needs `gc()`, which Node only exposes with `--expose-gc`, so `collectGarbage` turns it on at runtime.
 * Cleanup callbacks run in a later task after the collection, so the checks retry for a bounded time.
 */
class TestUnclosedDatabase extends Test
{
  // Control: shows the checks see an explicit close.

  function testChecksDetectClose()
  {
    var db = SQLite.open();
    var stmt = db.prepare("SELECT 1");
    var rawDatabase:RawSqlJsDatabase = @:privateAccess db.db;
    var rawStatement:RawSqlJsStatement = @:privateAccess stmt.statement;
    Assert.isFalse(isDatabaseClosed(rawDatabase));
    Assert.isFalse(isStatementFreed(rawStatement));

    stmt.close();
    Assert.isTrue(isStatementFreed(rawStatement));
    db.close();
    Assert.isTrue(isDatabaseClosed(rawDatabase));
  }

  @:timeout(10000)
  function testDatabaseClosedByGarbageCollection(async:Async)
  {
    var rawDatabase = openAndDropDatabase();
    waitUntil(() -> isDatabaseClosed(rawDatabase), "the dropped database was not closed", async);
  }

  // The database must not keep its statements' wrappers alive, so a dropped statement is freed while it stays open.

  @:timeout(10000)
  function testStatementFreedWhileDatabaseOpen(async:Async)
  {
    var db = SQLite.open();
    var rawStatement = prepareAndDropStatement(db);
    waitUntil(() -> isStatementFreed(rawStatement), "the dropped statement was not freed", async, () -> {
      Assert.equals(1, db.prepare("SELECT 1 AS v").executeQuery().next().v);
      db.close();
    });
  }

  // In their own functions, so no local variable of the test keeps the wrapper alive.

  static function openAndDropDatabase():RawSqlJsDatabase
  {
    var db = SQLite.open();
    db.prepare("CREATE TABLE t (x INTEGER)").executeStatement();
    db.prepare("SELECT 1").executeQuery().next();
    return @:privateAccess db.db;
  }

  static function prepareAndDropStatement(db:SQLiteDatabase):RawSqlJsStatement
  {
    var stmt = db.prepare("SELECT 1 AS v UNION ALL SELECT 2");
    stmt.executeQuery().next();
    return @:privateAccess stmt.statement;
  }

  static function isDatabaseClosed(rawDatabase:RawSqlJsDatabase):Bool
  {
    try
    {
      rawDatabase.exec("SELECT 1");
      return false;
    }
    catch (e:Exception)
    {
      // sql.js throws "Database closed" once the database is closed.
      return true;
    }
  }

  static function isStatementFreed(rawStatement:RawSqlJsStatement):Bool
  {
    try
    {
      rawStatement.step();
      rawStatement.reset();
      return false;
    }
    catch (e:Exception)
    {
      // sql.js throws "Statement closed" once the statement is freed.
      return true;
    }
  }

  /**
   * Collects garbage, then checks `condition` after the cleanup callbacks had a chance to run, for up to about
   * 2 seconds. Runs `then` before finishing if the condition was met.
   */
  static function waitUntil(condition:() -> Bool, failure:String, async:Async, ?then:() -> Void, attempts:Int = 200):Void
  {
    collectGarbage();
    Timer.delay(() -> {
      if (condition())
      {
        Assert.pass();
        if (then != null) then();
        async.done();
      }
      else if (attempts <= 1)
      {
        Assert.fail(failure);
        async.done();
      }
      else
      {
        waitUntil(condition, failure, async, then, attempts - 1);
      }
    }, 10);
  }

  /**
   * Runs a full garbage collection. Node only has `gc()` with `--expose-gc`, which `v8` can turn on at runtime;
   * a new `vm` context then has the function.
   */
  static function collectGarbage():Void
  {
    js.Syntax.code("(globalThis.gc || (require('v8').setFlagsFromString('--expose-gc'), require('vm').runInNewContext('gc')))()");
  }
}
