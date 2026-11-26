package sqlite._internal;

#if js
import haxe.Int64;

/**
 * A JavaScript `BigInt`.
 * Haxe 4.3 doesn't have externs for this, oops.
 * Converts through decimal strings, which is exact for every 64-bit value.
 */
abstract RawBigInt(Any)
{
  /**
   * @param value Any value.
   * @return Whether `value` is a `BigInt`.
   */
  public static inline function isBigInt(value:Any):Bool
  {
    return js.Syntax.typeof(value) == "bigint";
  }

  /**
   * @param value The value to convert.
   * @return `value` as a `BigInt`.
   */
  public static inline function fromInt64(value:Int64):RawBigInt
  {
    return js.Syntax.code("BigInt({0})", Int64.toStr(value));
  }

  /**
   * Throws if the value doesn't fit in 64 bits.
   * @return This value as an `Int64`.
   */
  public inline function toInt64():Int64
  {
    return Int64.parseString(js.Syntax.code("{0}.toString()", this));
  }
}
#end
