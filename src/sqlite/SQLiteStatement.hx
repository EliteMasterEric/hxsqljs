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
   * The name of each parameter at `index - 1`, or `null` if it has none. The length is the parameter count.
   * @see `SQLParameters.parse()`
   */
  private var parameterNames:Array<Null<String>>;

  /**
   * The values bound to parameters 1 to n, at indexes 0 to n - 1, with `null` for parameters not bound.
   * sql.js can only bind every parameter at once, and its `reset()` clears them, so they are kept here and passed
   * to sql.js by every `reset()`, which every execution starts with.
   */
  private var bindings:Array<RawSqlJsValue>;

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

  private function new(owner:SQLiteDatabase, statement:RawSqlJsStatement, parameterNames:Array<Null<String>>)
  {
    this.owner = owner;
    this.statement = statement;
    this.parameterNames = parameterNames;
    this.bindings = [for (_ in parameterNames) null];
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
    try
    {
      statement.bind(bindings);
    }
    catch (e:Exception)
    {
      throw SQLiteException.fromJs(e);
    }

    var error:Null<SQLiteException> = unthrownStepError;
    unthrownStepError = null;
    if (error != null) throw error;

    return this;
  }

  /**
   * Bind the `index`th parameter with the provided value, as a 32-bit number (or `NULL` if the input is null).
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if `index` is out of range, `MISUSE` if the statement has run since `reset()`.
   */
  public function bindInt(index:Int, value:Null<Int>):SQLiteStatement
  {
    if (value == null) return bindNull(index);
    return bindRaw(index, value);
  }

  /**
   * Bind the `index`th parameter with the provided value, as a 64-bit number (or `NULL` if the input is null).
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if `index` is out of range, `MISUSE` if the statement has run since `reset()`.
   */
  public function bindInt64(index:Int, value:Null<Int64>):SQLiteStatement
  {
    if (value == null) return bindNull(index);
    return bindRaw(index, RawBigInt.fromInt64(value));
  }

  /**
   * Bind the `index`th parameter with the provided value, as a floating point value (or `NULL` if the input is null).
   *
   * A value with no fractional part (such as `2.0`) binds as an INTEGER, because sql.js binds every whole JS number
   * that way. A column declared REAL converts it back to REAL; elsewhere it is stored, compared and read back as an
   * integer (`typeof()` gives `'integer'`, and `executeQuery()` returns an `Int`).
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if `index` is out of range, `MISUSE` if the statement has run since `reset()`.
   */
  public function bindFloat(index:Int, value:Null<Float>):SQLiteStatement
  {
    if (value == null) return bindNull(index);
    return bindRaw(index, value);
  }

  /**
   * Bind the `index`th parameter with the provided value, as a string (or `NULL` if the input is null).
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if `index` is out of range, `MISUSE` if the statement has run since `reset()`.
   */
  public function bindString(index:Int, value:Null<String>):SQLiteStatement
  {
    if (value == null) return bindNull(index);
    return bindRaw(index, value);
  }

  /**
   * Bind the `index`th parameter with the provided value, as a binary blob (or `NULL` if the input is null).
   * The bytes are copied, so later changes to `value` don't affect the statement.
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if `index` is out of range, `MISUSE` if the statement has run since `reset()`.
   */
  public function bindBytes(index:Int, value:Null<Bytes>):SQLiteStatement
  {
    if (value == null) return bindNull(index);
    return bindRaw(index, copyBytes(value));
  }

  /**
   * Binds the `index`th parameter with `NULL`.
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if `index` is out of range, `MISUSE` if the statement has run since `reset()`.
   */
  public function bindNull(index:Int):SQLiteStatement
  {
    return bindRaw(index, null);
  }

  /**
   * Bind the `index`th parameter with the provided value, as `TRUE` or `FALSE` (or `NULL` if the input is null).
   * The type in the table will be `INTEGER` since there is no boolean type.
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if `index` is out of range, `MISUSE` if the statement has run since `reset()`.
   */
  public function bindBool(index:Int, value:Null<Bool>):SQLiteStatement
  {
    if (value == null) return bindNull(index);
    return bindInt(index, value ? 1 : 0);
  }

  /**
   * Keeps `value` for the `index`th parameter, to bind on the next `reset()`.
   */
  private function bindRaw(index:Int, value:RawSqlJsValue):SQLiteStatement
  {
    checkBindable(index);
    checkNotStepped();
    bindings[index - 1] = value;
    return this;
  }

  /**
   * Check before binding a numbered parameter, and provide a specific error message if it fails.
   */
  private function checkBindable(index:Int):Void
  {
    checkOpen();
    if (index < 1 || index > parameterNames.length)
    {
      throw new SQLiteException(
        'Parameter index $index is out of range; the statement has ${parameterNames.length} parameters, numbered from 1',
        SQLiteResultCode.RANGE
      );
    }
  }

  /**
   * SQLite rejects binds once a statement has been stepped, until it is reset.
   */
  private function checkNotStepped():Void
  {
    if (stepped)
    {
      throw new SQLiteException("Cannot bind while the statement is running or after it has run; call reset() first", SQLiteResultCode.MISUSE);
    }
  }

  /**
   * Bind the named parameter with the provided value, as a 32-bit number (or `NULL` if the input is null).
   *
   * @param name The parameter's name including its prefix, such as `":id"`, `"@id"` or `"$id"`.
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the statement has no parameter with that name.
   */
  public function bindIntByName(name:String, value:Null<Int>):SQLiteStatement
  {
    return bindInt(parameterIndex(name), value);
  }

  /**
   * Bind the named parameter with the provided value, as a 64-bit number (or `NULL` if the input is null).
   *
   * @param name The parameter's name including its prefix, such as `":id"`, `"@id"` or `"$id"`.
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the statement has no parameter with that name.
   */
  public function bindInt64ByName(name:String, value:Null<Int64>):SQLiteStatement
  {
    return bindInt64(parameterIndex(name), value);
  }

  /**
   * Bind the named parameter with the provided value, as a floating point value (or `NULL` if the input is null).
   * A whole number binds as an INTEGER, as with `bindFloat()`.
   *
   * @param name The parameter's name including its prefix, such as `":id"`, `"@id"` or `"$id"`.
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the statement has no parameter with that name.
   */
  public function bindFloatByName(name:String, value:Null<Float>):SQLiteStatement
  {
    return bindFloat(parameterIndex(name), value);
  }

  /**
   * Bind the named parameter with the provided value, as a string (or `NULL` if the input is null).
   *
   * @param name The parameter's name including its prefix, such as `":id"`, `"@id"` or `"$id"`.
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the statement has no parameter with that name.
   */
  public function bindStringByName(name:String, value:Null<String>):SQLiteStatement
  {
    return bindString(parameterIndex(name), value);
  }

  /**
   * Bind the named parameter with the provided value, as a binary blob (or `NULL` if the input is null).
   *
   * @param name The parameter's name including its prefix, such as `":id"`, `"@id"` or `"$id"`.
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the statement has no parameter with that name.
   */
  public function bindBytesByName(name:String, value:Null<Bytes>):SQLiteStatement
  {
    return bindBytes(parameterIndex(name), value);
  }

  /**
   * Binds the named parameter with `NULL`.
   *
   * @param name The parameter's name including its prefix, such as `":id"`, `"@id"` or `"$id"`.
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the statement has no parameter with that name.
   */
  public function bindNullByName(name:String):SQLiteStatement
  {
    return bindNull(parameterIndex(name));
  }

  /**
   * Bind the named parameter with the provided value, as `TRUE` or `FALSE` (or `NULL` if the input is null).
   * The table stores the value as an integer.
   *
   * @param name The parameter's name including its prefix, such as `":id"`, `"@id"` or `"$id"`.
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the statement has no parameter with that name.
   */
  public function bindBoolByName(name:String, value:Null<Bool>):SQLiteStatement
  {
    return bindBool(parameterIndex(name), value);
  }

  /**
   * Bind the `index`th parameter with the provided value.
   * The type of `value` is checked at runtime and the appropriate function is called.
   * A whole `Float` is an `Int` at runtime on JS, so it binds as an INTEGER.
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `MISUSE` if the value has another type.
   */
  public function bind(index:Int, value:Any):SQLiteStatement
  {
    return bindRaw(index, toRawValue(value));
  }

  /**
   * Choose the bind for a value from its runtime type, as `bindInt()`, `bindInt64()` and the others would.
   * This allows `bindAll()` to check every value before binding anything.
   */
  private static function toRawValue(value:Any):RawSqlJsValue
  {
    switch (Type.typeof(value))
    {
      case TNull:
        return null;
      case TInt:
        return (value : Int);
      case TFloat:
        return (value : Float);
      case TBool:
        return (value : Bool) ? 1 : 0;
      case TClass(_) if (value is String):
        return (value : String);
      case TClass(_) if (value is Bytes):
        return copyBytes(value);
      // On JS every Int64 is a class instance, including ones that fit in 32 bits.
      case TClass(_) if (Int64.isInt64(value)):
        return RawBigInt.fromInt64(value);
      case other:
        throw new SQLiteException('Can\'t bind a value of type $other; use Int, Int64, Float, Bool, String, Bytes or null', SQLiteResultCode.MISUSE);
    }
  }

  /**
   * @return A copy of `bytes`, since bound values are passed to sql.js again later.
   */
  private static function copyBytes(bytes:Bytes):Uint8Array
  {
    return new Uint8Array(bytes.getData(), 0, bytes.length).slice();
  }

  /**
   * Bind the named parameter with the provided value.
   * The type of `value` is checked at runtime and the appropriate function is called.
   *
   * @param name The parameter's name including its prefix, such as `":id"`, `"@id"` or `"$id"`.
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the statement has no parameter with that name,
   *   `MISUSE` if the value has a type `bind()` doesn't support.
   */
  public function bindByName(name:String, value:Any):SQLiteStatement
  {
    return bind(parameterIndex(name), value);
  }

  /**
   * Bind the `index`th parameter with the provided value, converted to JSON text (or `NULL` if the input is null).
   *
   * Wrap the parameter in `json(?)` in the SQL query to perform json operations on it.
   * NOTE: Don't pass a `String` in here, or else it will be JSON.stringify'd twice.
   *
   * @return Self, for chaining calls.
   */
  public function bindJson(index:Int, value:Any):SQLiteStatement
  {
    return bindString(index, value == null ? null : haxe.Json.stringify(value));
  }

  /**
   * Bind the named parameter with the provided value, converted to JSON text.
   *
   * @param name The parameter's name including its prefix, such as `":id"`, `"@id"` or `"$id"`.
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the statement has no parameter with that name.
   */
  public function bindJsonByName(name:String, value:Any):SQLiteStatement
  {
    return bindJson(parameterIndex(name), value);
  }

  /**
   * Bind every parameter in order, `values[0]` to parameter 1 and so on.
   * The type of `value` is checked at runtime and the appropriate function is called.
   * Named parameters are numbered in order of first appearance, so this binds them too.
   *
   * Every value is checked before any is bound, so an error leaves the earlier bindings in place.
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if the number of values doesn't match the number of parameters,
   *   `MISUSE` if a value has a type `bind()` doesn't support.
   */
  public function bindAll(values:Array<Any>):SQLiteStatement
  {
    checkOpen();
    if (values == null) throw new SQLiteException("Values array is null", SQLiteResultCode.MISUSE);
    // An unbound parameter would silently keep its previous value (or NULL), so require one value for each.
    if (values.length != parameterNames.length)
    {
      throw new SQLiteException('Got ${values.length} values for a statement with ${parameterNames.length} parameters', SQLiteResultCode.RANGE);
    }

    var rawValues:Array<RawSqlJsValue> = [for (value in values) toRawValue(value)];
    checkNotStepped();
    bindings = rawValues;
    return this;
  }

  /**
   * Bind every parameter by name.
   * The map must have exactly one value for each named parameter, with names including their prefix.
   * Example: `[":name" => "Bob", ":age" => 25]`.
   * Every pair is checked before any is bound, so an error leaves the earlier bindings in place.
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if a parameter has no value, a name isn't a parameter of the statement,
   *   or the statement has a positional parameter (bind those with `bindAll()` or `bind()`).
   *   `MISUSE` if a value has a type `bind()` doesn't support.
   */
  public function bindAllByName(values:Map<String, Any>):SQLiteStatement
  {
    checkOpen();
    if (values == null) throw new SQLiteException("Values map is null", SQLiteResultCode.MISUSE);

    var newBindings:Array<Binding> = [for (name => value in values) {
      index: parameterIndex(name),
      value: toRawValue(value)
    }];
    applyBindings(newBindings);
    return this;
  }

  /**
   * Bind every parameter from the fields of an anonymous structure, choosing each bind as `bind()` does.
   * A field matches the parameter with its name and ANY prefix, so `{name: "Bob", age: 25}` binds `:name` or `@age`.
   *
   * The structure must have exactly one field for each named parameter.
   * Every field is checked before any is bound, so an error leaves the earlier bindings in place.
   *
   * @return Self, for chaining calls.
   * @throws SQLiteException `RANGE` if a parameter has no field, a field doesn't match a parameter,
   *   or the statement has a positional or numbered parameter (`?`, `?1`; bind those with `bindAll()` or `bind()`).
   *   `MISUSE` if `values` isn't an anonymous structure, a value has a type `bind()` doesn't support,
   *   or two parameters differ only in their prefix (such as `:name` and `@name`).
   */
  public function bindObject(values:Any):SQLiteStatement
  {
    checkOpen();
    if (!Type.typeof(values).match(TObject))
    {
      throw new SQLiteException('bindObject() needs an anonymous structure, got ${Type.typeof(values)}', SQLiteResultCode.MISUSE);
    }

    var newBindings:Array<Binding> = [];
    for (field in Reflect.fields(values))
    {
      var index:Int = 0;
      for (prefix in [":", "@", "$"])
      {
        var prefixedIndex:Int = parameterIndexOrZero(prefix + field);
        if (prefixedIndex == 0) continue;
        if (index != 0)
        {
          throw new SQLiteException('More than one parameter is named "$field" with different prefixes; bind them with bindByName()', SQLiteResultCode.MISUSE);
        }
        index = prefixedIndex;
      }
      if (index == 0) throw new SQLiteException('Field "$field" doesn\'t match a parameter', SQLiteResultCode.RANGE);
      newBindings.push({
        index: index,
        value: toRawValue(Reflect.field(values, field))
      });
    }
    applyBindings(newBindings);
    return this;
  }

  /**
   * Binds `newBindings`, which must have a value for every parameter of the statement.
   * An unbound parameter would silently keep its previous value (or NULL).
   *
   * @throws SQLiteException `RANGE` if a parameter has no value, or no name (a `?`, or a gap left by a numbered parameter such as `?3`).
   *   `MISUSE` if the statement has run since `reset()`.
   */
  private function applyBindings(newBindings:Array<Binding>):Void
  {
    var bound:Array<Bool> = [for (_ in parameterNames) false];
    for (binding in newBindings)
    {
      bound[binding.index - 1] = true;
    }

    for (i in 0...parameterNames.length)
    {
      if (bound[i]) continue;
      var name:Null<String> = parameterNames[i];
      if (name == null)
      {
        throw new SQLiteException('Parameter ${i + 1} has no name; bind positional parameters with bindAll() or bind()', SQLiteResultCode.RANGE);
      }
      throw new SQLiteException('No value for parameter "$name"', SQLiteResultCode.RANGE);
    }

    checkNotStepped();
    for (binding in newBindings)
    {
      bindings[binding.index - 1] = binding.value;
    }
  }

  /**
   * Look up the numeric index of a named parameter, starting at `1`.
   * A name used more than once in the SQL has one index, so binding it sets every use.
   *
   * @throws SQLiteException `RANGE` if the statement has none with that name.
   */
  private function parameterIndex(name:String):Int
  {
    var index:Int = parameterIndexOrZero(name);
    if (index == 0)
    {
      var hint:String = ~/^[:@$?]/.match(name) ? "" : '; include its prefix, such as ":$name"';
      throw new SQLiteException('No parameter named "$name" in the statement$hint', SQLiteResultCode.RANGE);
    }
    return index;
  }

  /**
   * Look up the numeric index of a named parameter, starting at `1`.
   * Names are compared exactly, as SQLite does.
   *
   * @return The index, or `0` if the statement has none with that name.
   */
  private function parameterIndexOrZero(name:String):Int
  {
    checkOpen();
    if (name == null) throw new SQLiteException("Parameter name is null", SQLiteResultCode.MISUSE);
    // Matches libsqlite3, where the name is a C string that would end at a NUL and match a shorter name.
    if (name.indexOf("\x00") != -1) throw new SQLiteException("Parameter name contains a NUL character", SQLiteResultCode.MISUSE);

    return parameterNames.indexOf(name) + 1;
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

    bindings = [for (_ in parameterNames) null];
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
   * @throws SQLiteException `MISUSE` if two result columns have the same name (such as from a join), use `AS` to alias.
   */
  public function executeQuery():Iterator<Dynamic>
  {
    reset();
    var thisExecution:Int = execution;

    var hasRow:Bool = step();

    // Read the columns after the first step, since that step recompiles the statement if the schema changed.
    var columnNames:Array<String> = statement.getColumnNames();
    for (i => name in columnNames)
    {
      // Rows are keyed by column name, so a second column with the same name would overwrite the first.
      if (columnNames.indexOf(name) != i)
      {
        // Don't leave the statement mid-execution.
        reset();
        throw new SQLiteException('Duplicate column name "$name" in the query result; give the columns distinct names with AS', SQLiteResultCode.MISUSE);
      }
    }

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

/**
 * A checked value for one parameter.
 * Functions like `bindAll()` check each value before applying.
 */
private typedef Binding =
{
  var index:Int;
  var value:RawSqlJsValue;
}
#end
