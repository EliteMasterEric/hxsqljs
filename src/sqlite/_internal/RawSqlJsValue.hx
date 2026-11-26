package sqlite._internal;

#if js
import haxe.DynamicAccess;
import haxe.extern.EitherType;
import js.lib.Uint8Array;

/**
 * A value sql.js binds or returns.
 *
 * - 32-bit integers bind as INTEGER
 * - RawBigInt binds as INTEGER
 * - floating point numbers bind as REAL
 * - String binds as TEXT
 * - Uint8Array binds as BLOB
 * - Bool binds as INTEGER (TRUE/FALSE = 1/0)
 * - `null` binds as NULL 
 */
abstract RawSqlJsValue(Any) from Float from String from RawBigInt from Uint8Array from Bool
{
}

/**
 * Values for the bound parameters of a statement.
 * 
 * An array binds numbered parameters 1 to n in order.
 * An object binds named parameters keyed with their prefix.
 */
typedef RawSqlJsBindParams = EitherType<Array<RawSqlJsValue>, DynamicAccess<RawSqlJsValue>>;

/**
 * Options for reading rows.
 */
typedef RawSqlJsGetConfig =
{
  /**
   * If `true`, integer columns return `RawBigInt`.
   * If `false`, integer columns return numbers, which lose precision at high values.
   */
  var ?useBigInt:Bool;
}
#end
