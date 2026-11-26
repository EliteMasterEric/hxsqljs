package regression;

import haxe.Exception;
import sqlite.SQLite;
import sqlite.SQLiteException;
import sqlite.SQLiteResultCode;
import utest.Assert;
import utest.Test;

/**
 * `executeStatement` must run a statement that returns rows to completion. It used to throw
 * "another row available" and leave the statement active, holding its lock.
 */
class TestExecuteStatementRows extends Test
{
  function testPragmaReturningRow()
  {
    var db = SQLite.open();
    db.prepare("PRAGMA cache_size").executeStatement();
    Assert.pass();
    db.close();
  }

  function testSelectReturningRows()
  {
    var db = SQLite.open();
    db.prepare("SELECT 1 UNION ALL SELECT 2").executeStatement();
    Assert.pass();
    db.close();
  }

  // Control: shows that an unfinished statement on a table stops `DROP TABLE` with `LOCKED`.

  function testUnfinishedStatementLocksTable()
  {
    var db = SQLite.open();
    db.prepare("CREATE TABLE t (x INTEGER)").executeStatement();
    var insert = db.prepare("INSERT INTO t (x) VALUES (1), (2) RETURNING x");
    insert.executeQuery().next();

    try
    {
      db.prepare("DROP TABLE t").executeStatement();
      Assert.fail("DROP TABLE succeeded while a statement was unfinished");
    }
    catch (e:SQLiteException)
    {
      Assert.equals(SQLiteResultCode.LOCKED, e.code);
    }
    db.close();
  }

  function testInsertReturningReleasesLock()
  {
    var db = SQLite.open();
    db.prepare("CREATE TABLE t (x INTEGER)").executeStatement();
    db.prepare("INSERT INTO t (x) VALUES (1), (2) RETURNING x").executeStatement();
    Assert.equals(2, db.prepare("SELECT count(*) AS n FROM t").executeQuery().next().n);

    // Only possible once the insert has finished.
    try
    {
      db.prepare("DROP TABLE t").executeStatement();
      Assert.pass();
    }
    catch (e:Exception)
    {
      Assert.fail('Could not drop the table: ${e.message}');
    }
    db.close();
  }
}
