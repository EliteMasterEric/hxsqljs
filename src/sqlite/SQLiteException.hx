package sqlite;

#if js
import haxe.Exception;
// Also imports SQLiteExtendedResultCode, which is declared in the same module.
import sqlite.SQLiteResultCode;
import sqlite._internal.RawSqlJsError;

/**
 * An exception representing an error from SQLite.
 */
class SQLiteException extends Exception
{
  /**
   * The primary result code, such as `SQLiteResultCode.CONSTRAINT` or `SQLiteResultCode.BUSY`.
   */
  public final code:SQLiteResultCode;

  /**
   * The extended result code. Can provide more detailed information about an error.
   * Equal to `code` when there is no more specific value.
   * @see https://www.sqlite.org/rescode.html#extrc
   */
  public final extendedCode:SQLiteExtendedResultCode;

  /**
   * @param message The error message.
   * @param code The primary result code.
   * @param extendedCode The extended result code. Defaults to `code`.
   * @param previous The error that caused this one, if any.
   */
  public function new(message:String, code:SQLiteResultCode, ?extendedCode:SQLiteExtendedResultCode, ?previous:Exception)
  {
    super(message, previous);
    this.code = code;
    this.extendedCode = extendedCode ?? code.toExtendedResultCode();
  }

  /**
   * Converts an error thrown by sql.js, keeping it as `previous`.
   * SQLite errors keep their codes. sql.js's own checks throw strings, which become `MISUSE`, or plain `Error`s
   * without a code (such as a failed `export()`), which become `ERROR`.
   * Anything else (such as a `TypeError`) is a bug in the wrapper or sql.js, and becomes `INTERNAL`.
   */
  @:allow(sqlite)
  private static function fromJs(error:Exception):SQLiteException
  {
    var thrown:Any = error.native;
    if (Std.isOfType(thrown, RawSqlJsError))
    {
      var sqlJsError:RawSqlJsError = cast thrown;
      if (sqlJsError.errcode != null)
      {
        var extendedCode:SQLiteExtendedResultCode = sqlJsError.errcode;
        return new SQLiteException(sqlJsError.message, extendedCode.toResultCode(), extendedCode, error);
      }
      if (sqlJsError.name == "Error") return new SQLiteException(sqlJsError.message, SQLiteResultCode.ERROR, null, error);
    }
    if (Std.isOfType(thrown, String)) return new SQLiteException(cast thrown, SQLiteResultCode.MISUSE, null, error);
    return new SQLiteException('Unexpected error from sql.js: ${error.message}', SQLiteResultCode.INTERNAL, null, error);
  }
}
#end
