package sqlite;

#if js
import haxe.Exception;
import haxe.Int64;
import haxe.io.Bytes;
import js.lib.Uint8Array;
import sqlite._internal.RawBigInt;
import sqlite._internal.RawFinalizationRegistry;
import sqlite._internal.RawSqlJsStatement;
import sqlite._internal.RawSqlJsValue;

/**
 * Represents a prepared SQL statement to be performed.
 *
 * NOTES:
 * - Bind values and execute the query rather than concatenating strings to avoid SQL injection attacks.
 * - Call `executeStatement()` to ignore results or `executeQuery()` to get result rows to iterate over.
 * - Call `reset()`, then bind new values to reuse the statement. `clearBindings()` sets every value back to `NULL`.
 * @see https://www.sqlite.org/cintro.html
 */
@:allow(sqlite.SQLiteDatabase)
class SQLiteStatement
{
  /**
   * Frees statements whose wrapper was garbage collected without `close()`.
   * The held value is the raw statement, which doesn't reference the wrapper.
   */
  private static final finalizer:RawFinalizationRegistry<RawSqlJsStatement> = new RawFinalizationRegistry(onCollected);

  /**
   * The database connection associated with this statement.
   */
  private var owner:SQLiteDatabase;

  /**
   * The sql.js statement. `null` once closed.
   */
  private var statement:Null<RawSqlJsStatement>;

  /**
   * The values bound to parameters 1 to n, at indexes 0 to n - 1, with `null` for parameters in between.
   * sql.js can only bind every parameter at once, and its `reset()` clears them, so they are kept here and bound again.
   */
  private var bindings:Array<RawSqlJsValue> = [];

  /**
   * Whether the statement was stepped since the last reset. SQLite rejects binds then.
   */
  private var stepped:Bool = false;

  /**
   * Whether the last step returned a row, so the statement is in the middle of executing.
   */
  private var busy:Bool = false;

  /**
   * An error fetching the next row of `executeQuery()`, until the iterator throws it.
   * If it never does, `reset()` throws it instead.
   */
  private var unthrownStepError:Null<SQLiteException> = null;

  /**
   * Increments every time `reset()` gets called.
   */
  private var execution:Int = 0;

  private function new(owner:SQLiteDatabase, statement:RawSqlJsStatement)
  {
    this.owner = owner;
    this.statement = statement;
    finalizer.register(this, statement, this);
  }

  private static function onCollected(statement:RawSqlJsStatement):Void
  {
    // Nothing can catch an error from a finalizer. Freeing a statement whose database is closed does nothing.
    try
    {
      statement.free();
    }
    catch (e:Exception) {}
  }

  /**
   * Finalize the statement and frees its resources.
   * It cannot be reused after this.
   */
  public function close():Void
  {
    if (statement == null) return;

    // `free()` returns false after a failed step, which was already reported.
    statement.free();
    finalizer.unregister(this);
    statement = null;
  }

  /**
   * Resets the statement so it can be bound and executed again. Bound values are kept.
   * Iterators returned by earlier `executeQuery()` calls throw after this.
   * Throws a step error of the last execution that was not already thrown.
   * @return Self, for chaining calls.
   */
  public function reset():SQLiteStatement
  {
    checkOpen();

    execution++;
    stepped = false;
    busy = false;
    // sql.js's `bind()` resets the statement and clears its bindings first.
    bindAll();

    var error:Null<SQLiteException> = unthrownStepError;
    unthrownStepError = null;
    if (error != null) throw error;

    return this;
  }

  /**
   * Bind the `index`th parameter with the provided value, as a 32-bit number.
   *
   * @return Self, for chaining calls.
   */
  public function bindInt(index:Int, value:Int):SQLiteStatement
  {
    return bind(index, value);
  }

  /**
   * Bind the `index`th parameter with the provided value, as a 64-bit number.
   *
   * @return Self, for chaining calls.
   */
  public function bindInt64(index:Int, value:Int64):SQLiteStatement
  {
    return bind(index, RawBigInt.fromInt64(value));
  }

  /**
   * Bind the `index`th parameter with the provided value, as a floating point value.
   *
   * A value with no fractional part (such as `2.0`) binds as an INTEGER, because sql.js binds every whole JS number
   * that way. A column declared REAL converts it back to REAL; elsewhere it is stored, compared and read back as an
   * integer (`typeof()` gives `'integer'`, and `executeQuery()` returns an `Int`).
   *
   * @return Self, for chaining calls.
   */
  public function bindFloat(index:Int, value:Float):SQLiteStatement
  {
    return bind(index, value);
  }

  /**
   * Bind the `index`th parameter with the provided value, as a string (or `NULL` if the input is null).
   *
   * @return Self, for chaining calls.
   */
  public function bindString(index:Int, value:Null<String>):SQLiteStatement
  {
    if (value == null) return bindNull(index);
    return bind(index, value);
  }

  /**
   * Bind the `index`th parameter with the provided value, as a binary blob (or `NULL` if the input is null).
   * The bytes are copied, so later changes to `value` don't affect the statement.
   *
   * @return Self, for chaining calls.
   */
  public function bindBytes(index:Int, value:Null<Bytes>):SQLiteStatement
  {
    if (value == null) return bindNull(index);
    return bind(index, new Uint8Array(value.getData(), 0, value.length).slice());
  }

  /**
   * Binds the `index`th parameter with `NULL`.
   *
   * @return Self, for chaining calls.
   */
  public function bindNull(index:Int):SQLiteStatement
  {
    return bind(index, null);
  }

  private function bind(index:Int, value:RawSqlJsValue):SQLiteStatement
  {
    checkOpen();
    if (index < 1) throw new SQLiteException('Parameter index $index is out of range: indexes start at 1', SQLiteResultCode.RANGE);
    if (stepped)
    {
      throw new SQLiteException("Cannot bind values after the statement has been executed; call reset() first", SQLiteResultCode.MISUSE);
    }

    var previousLength:Int = bindings.length;
    var previousValue:RawSqlJsValue = bindings[index - 1];
    // sql.js rejects the `undefined` that a gap in the array would hold.
    while (bindings.length < index)
    {
      bindings.push(null);
    }
    bindings[index - 1] = value;

    try
    {
      if (value == null)
      {
        // sql.js ignores the result of binding NULL, so check the index with a non-null value first.
        bindings[index - 1] = 0;
        statement.bind(bindings);
        bindings[index - 1] = null;
      }
      // Binding everything again reports an out-of-range index now rather than at the next execution.
      statement.bind(bindings);
    }
    catch (e:Exception)
    {
      // Earlier values were all bound successfully before, so only this one failed.
      if (index > previousLength)
      {
        bindings.resize(previousLength);
      }
      else
      {
        bindings[index - 1] = previousValue;
      }
      throw SQLiteException.fromJs(e);
    }
    return this;
  }

  /**
   * Binds `bindings` again, after sql.js cleared them.
   */
  private function bindAll():Void
  {
    try
    {
      statement.bind(bindings);
    }
    catch (e:Exception)
    {
      // Every value was bound successfully before.
      throw SQLiteException.fromJs(e);
    }
  }

  /**
   * Sets every parameter back to `NULL`.
   * `reset()` resets the statement while keeping bound values,
   * so call this to reuse the prepared statement with new values!
   *
   * Throws if the statement is in the middle of executing, make sure to call `reset()` first.
   * @return Self, for chaining calls.
   */
  public function clearBindings():SQLiteStatement
  {
    checkOpen();

    // Matches SQLite, where a running statement holds shallow copies of its bound values.
    if (busy)
    {
      throw new SQLiteException("Cannot clear bindings while the statement is executing; call reset() first", SQLiteResultCode.MISUSE);
    }

    bindings = [];
    bindAll();
    return this;
  }

  /**
   * Resets the statement and runs it to completion.
   * Any rows it returns are discarded, use `executeQuery()` if you care about the results.
   */
  public function executeStatement():Void
  {
    reset();

    while (step()) {}
  }

  /**
   * Advance the statement to the next result row.
   * @return `true` if there is a row, `false` once the statement is done. Throws the step's error.
   */
  private function step():Bool
  {
    stepped = true;
    try
    {
      busy = statement.step();
    }
    catch (e:Exception)
    {
      busy = false;
      throw SQLiteException.fromJs(e);
    }
    return busy;
  }

  private function checkOpen():Void
  {
    if (statement == null || owner.closed) throw new SQLiteException("Statement is closed", SQLiteResultCode.MISUSE);
  }

  /**
   * Resets the statement and runs it with the bound parameters.
   *
   * @return An `Iterator<Dynamic>` over each row in the query results.
   *   The rows are anonymous structures, where each column is a field on the object.
   */
  public function executeQuery():Iterator<Dynamic>
  {
    reset();
    var thisExecution:Int = execution;

    var hasRow:Bool = step();

    // Read the columns after the first step, since that step recompiles the statement if the schema changed.
    var columnNames:Array<String> = statement.getColumnNames();

    // An error fetching the next row is kept and thrown by the next `hasNext()` or `next()` call,
    // so the row already fetched is still returned.
    var nextRowError:Null<SQLiteException> = null;

    function checkCurrent():Void
    {
      checkOpen();
      if (execution != thisExecution)
      {
        throw new SQLiteException("Iterator is out of date: its statement was reset or executed again", SQLiteResultCode.MISUSE);
      }
      if (nextRowError != null)
      {
        unthrownStepError = null;
        throw nextRowError;
      }
    }

    // Returns an Iterator, which provides hasNext() and next().
    // You can loop over this to fetch values one at a time as needed,
    // or use Lambda.array() to just get an Array of values.
    return {
      hasNext: () ->
      {
        checkCurrent();
        return hasRow;
      },
      next: () ->
      {
        checkCurrent();
        // We've already read the last row in the query results.
        if (!hasRow) return null;

        var row:Dynamic = readRow(columnNames);
        try
        {
          hasRow = step();
        }
        catch (e:SQLiteException)
        {
          hasRow = false;
          nextRowError = e;
          unthrownStepError = e;
        }
        return row;
      }
    };
  }

  /**
   * @return The current row, as an object with a field per column.
   */
  private function readRow(columnNames:Array<String>):Dynamic
  {
    var values:Array<RawSqlJsValue> = statement.get(null, {useBigInt: true});
    var row:Dynamic = {};
    for (i in 0...columnNames.length)
    {
      Reflect.setField(row, columnNames[i], toHaxeValue(values[i]));
    }
    return row;
  }

  /**
   * Converts a column value from sql.js: INTEGER to `Int` (or `Int64` when it doesn't fit in 32 bits), and BLOB to `Bytes`.
   * REAL, TEXT and NULL are already `Float`, `String` and `null`.
   */
  private static function toHaxeValue(value:RawSqlJsValue):Dynamic
  {
    if (RawBigInt.isBigInt(value))
    {
      var int64:Int64 = (cast value : RawBigInt).toInt64();
      if (int64.high == int64.low >> 31)
      {
        return int64.low;
      }
      else
      {
        return int64;
      }
    }
    if (Std.isOfType(value, Uint8Array))
    {
      // sql.js returns a new array of exactly the blob's length.
      return Bytes.ofData((cast value : Uint8Array).buffer);
    }
    return value;
  }
}
#end
