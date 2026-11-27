package cases;

import haxe.DynamicAccess;
import sqlite.SQLite;
import sqlite.SQLiteDatabase;
import sqlite._internal.RawSqlJsStatement;
import sqlite._internal.RawSqlJsValue;
import utest.Assert;
import utest.Test;

/**
 * `SQLParameters` finds parameters in the SQL text, since sql.js doesn't export SQLite's parameter functions.
 * These compare it with SQLite, through sql.js's own binds on the raw statement.
 */
class TestParameterParsing extends Test
{
  /**
   * Each query's columns, with the parameter token of each column that is one, or `null` for other columns.
   */
  static final CASES:Array<{sql:String, columns:Array<Null<String>>}> = [
    {sql: "SELECT :a, ?5, $b::c(x), @d, #e, :a", columns: [":a", "?5", "$b::c(x)", "@d", "#e", ":a"]},
    // A number that already has a name keeps it, so `?1` is unnamed here.
    {sql: "SELECT :a, ?1, ?, :a", columns: [":a", "?1", "?", ":a"]},
    {sql: "SELECT ?2, ?, ?1, ?", columns: ["?2", "?", "?1", "?"]},
    {sql: "SELECT ?, ?1", columns: ["?", "?1"]},
    {sql: "SELECT ?007, ?7", columns: ["?007", "?7"]},
    {sql: "SELECT ':x', ? /* :y */, :real -- ?c\n, 'it''s :q', :r", columns: [null, "?", ":real", null, ":r"]},
    {sql: "SELECT a$b, :n FROM (SELECT 1 AS a$b)", columns: [null, ":n"]},
    {sql: "SELECT \"a?b\", [:w], `$v`, :u FROM (SELECT 1 AS \"a?b\", 2 AS [:w], 3 AS `$v`)", columns: [null, null, null, ":u"]},
    {sql: "SELECT x'3a61', 1e5, 1.5, .5, :é, :名前, :😀", columns: [null, null, null, null, ":é", ":名前", ":😀"]},
    {sql: "SELECT :a::b, @a, $a, :a, $a(1)", columns: [":a::b", "@a", "$a", ":a", "$a(1)"]},
    {sql: "/* ?1 */ SELECT ?3 -- ?4", columns: ["?3"]},
    {sql: "SELECT 1", columns: [null]},
  ];

  var db:SQLiteDatabase;

  function setup()
  {
    db = SQLite.open();
  }

  function teardown()
  {
    db.close();
  }

  function testMatchesSQLite()
  {
    for (testCase in CASES)
    {
      var statement = db.prepare(testCase.sql);
      var raw:RawSqlJsStatement = @:privateAccess statement.statement;
      var names:Array<Null<String>> = @:privateAccess statement.parameterNames;

      Assert.equals(parameterCount(raw), names.length, testCase.sql);

      // Bind each parameter with its own index, so each column shows which index SQLite gave its parameter.
      raw.bind([for (i in 0...names.length) (i + 1 : RawSqlJsValue)]);
      raw.step();
      var indexes:Array<RawSqlJsValue> = raw.get();

      for (column => token in testCase.columns)
      {
        if (token == null || token == "?") continue;
        // sql.js binds an object by name with sqlite3_bind_parameter_index, and skips names SQLite doesn't know.
        var byName:DynamicAccess<RawSqlJsValue> = {};
        byName.set(token, "bound");
        raw.bind(byName);
        raw.step();
        var known:Bool = raw.get()[column] == ("bound" : RawSqlJsValue);
        var expected:Int = known ? Std.int(cast indexes[column]) : 0;
        Assert.equals(expected, names.indexOf(token) + 1, '${testCase.sql}: $token');
      }
      statement.close();
    }
  }

  /**
   * @return SQLite's parameter count: binding more values than that fails with `RANGE`.
   */
  static function parameterCount(raw:RawSqlJsStatement):Int
  {
    var count:Int = 0;
    while (true)
    {
      try
      {
        raw.bind([for (_ in 0...count + 1) (0 : RawSqlJsValue)]);
      }
      catch (e:haxe.Exception)
      {
        return count;
      }
      count++;
    }
  }
}
