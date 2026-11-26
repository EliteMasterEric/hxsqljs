package sqlite._internal;

#if js
/**
 * JavaScript's `FinalizationRegistry` (ES2021).
 * Haxe 4.3 doesn't have externs for this, oops.
 * 
 * Calls `cleanup(heldValue)` some time after a registered target is garbage collected, or never.
 */
@:native("FinalizationRegistry")
extern class RawFinalizationRegistry<T>
{
  /**
   * @param cleanup A function called some time after a target is garbage collected.
   * NOTE: heldValue can't actually hold a reference to target, or you'll never garbage collect!
   */
  function new(cleanup:(heldValue:T) -> Void);

  /**
   * @param target The object to watch.
   * @param heldValue Passed to `cleanup`.
   * @param unregisterToken Pass this to `unregister` to cancel the cleanup.
   */
  function register(target:
    {}, heldValue:T, ?unregisterToken:
      {}):Void;

  /**
   * @return Whether any registration used `unregisterToken`.
   */
  function unregister(unregisterToken:
    {}):Bool;
}
#end
