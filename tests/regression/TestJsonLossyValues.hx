package regression;

import haxe.Int64;
import haxe.io.Bytes;
import sqlite.SQLite;
import sqlite.SQLiteException;
import utest.Assert;
import utest.Test;

/**
 * `bindJson` must not silently write a value that `haxe.Json.stringify` can't represent.
 * The writer turns classes it doesn't know into objects of their fields.
 * Either a faithful encoding or an `SQLiteException` is acceptable.
 */
class TestJsonLossyValues extends Test
{
  // On JS, an Int64 is an object with `high` and `low` fields, which haxe.Json.stringify writes as they are.
  @:ignore("bindJson writes an Int64 as an object of its high and low fields; enable once bindJson rejects or encodes Int64")
  function testInt64()
  {
    var json = bindJsonText({
      n: Int64.make(1, 0)
    });
    if (json != null)
    {
      Assert.equals('{"n":4294967296}', json);
    }
    else
    {
      Assert.pass();
    }
  }

  @:ignore("bindJson writes Bytes as an object of their fields; enable once bindJson rejects Bytes")
  function testBytes()
  {
    // JSON has no binary type, so there is no faithful encoding.
    var json = bindJsonText({
      b: Bytes.ofString("ab")
    });
    Assert.isNull(json, 'Bytes were bound as $json');
  }

  /**
   * @return The bound JSON text, or `null` if `bindJson` threw.
   */
  static function bindJsonText(value:Any):Null<String>
  {
    var db = SQLite.open();
    try
    {
      var text:String = db.prepare("SELECT ? AS json").bindJson(1, value).executeQuery().next().json;
      db.close();
      return text;
    }
    catch (e:SQLiteException)
    {
      db.close();
      return null;
    }
  }
}
