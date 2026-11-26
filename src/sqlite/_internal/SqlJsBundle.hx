package sqlite._internal;

#if macro
import haxe.io.Path;
import haxe.macro.Context;
import haxe.macro.Expr;
import sys.FileSystem;
import sys.io.File;
#end

/**
 * Embeds the vendored sql.js (`lib/sql-wasm-inline.js`) into the JS output.
 */
class SqlJsBundle
{
  /**
   * Macro that loads the JavaScript from file, and embeds it as plain code at build time.
   *
   * @return The bundle as raw JS code.
   */
  public static macro function load():Expr
  {
    // Completion doesn't need the 1 MB bundle; the result type comes from the caller.
    if (Context.defined("display")) return macro null;

    // The bundle runs inside a function whose `module`, `exports` and `define` parameters are undefined.
    // It assigns `module = undefined` and `module.exports = ...`, which would otherwise replace the exports of
    // the Haxe output on Node and throw in strict mode in browsers. It also keeps `initSqlJs` out of the global scope.

    var thisFile:String = FileSystem.absolutePath(Context.getPosInfos((macro null).pos).file);
    var bundlePath:String = Path.normalize(Path.join([
      Path.directory(thisFile),
      "../../../lib/sql-wasm-inline.js"
    ]));
    if (!FileSystem.exists(bundlePath))
    {
      Context.error('sql.js bundle not found at $bundlePath', Context.currentPos());
    }

    // Rebuild the calling module when the bundle changes (for the compilation server).
    Context.registerModuleDependency(Context.getLocalModule(), bundlePath);

    var code:String = '(function (module, exports, define) {\n${File.getContent(bundlePath)}\nreturn initSqlJs;\n})()';
    return macro js.Syntax.plainCode($v{code});
  }
}
