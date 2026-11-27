package sqlite._internal;

#if js
/**
 * Finds the parameters of a prepared statement and numbers them as SQLite does.
 * sql.js doesn't export `sqlite3_bind_parameter_count` or `sqlite3_bind_parameter_name`, and its
 * `sqlite3_bind_parameter_index` needs a statement pointer that its JS API doesn't expose.
 *
 * Follows SQLite's tokenizer (`sqlite3GetToken` in `tokenize.c`) for parameters and for the tokens that can hold
 * parameter-like text (strings, quoted identifiers, comments, identifiers, numbers), and
 * `sqlite3ExprAssignVarNumber` for the numbering. The SQL must be one statement that SQLite has prepared,
 * so its invalid tokens don't need handling.
 */
class SQLParameters
{
  /**
   * @param sql The text of a prepared statement, from `RawSqlJsStatement.getSQL()`.
   * @return The name of each parameter at `index - 1`, including its prefix (such as `":id"` or `"?3"`), or `null`
   *   for a parameter with no name (a `?`, or a number skipped by `?NNN`). The length is the parameter count.
   */
  public static function parse(sql:String):Array<Null<String>>
  {
    var names:Array<Null<String>> = [];
    var i:Int = 0;
    while (i < sql.length)
    {
      var c:Int = charAt(sql, i);
      if (c == "-".code && charAt(sql, i + 1) == "-".code)
      {
        i += 2;
        while (charAt(sql, i) != 0 && charAt(sql, i) != "\n".code)
        {
          i++;
        }
      }
      else if (c == "/".code && charAt(sql, i + 1) == "*".code)
      {
        var end:Int = sql.indexOf("*/", i + 2);
        i = end < 0 ? sql.length : end + 2;
      }
      else if (c == "'".code || c == '"'.code || c == "`".code)
      {
        // A doubled delimiter stands for itself and doesn't end the token.
        i++;
        while (charAt(sql, i) != 0)
        {
          if (charAt(sql, i) == c && charAt(sql, i + 1) != c)
          {
            i++;
            break;
          }
          i += charAt(sql, i) == c ? 2 : 1;
        }
      }
      else if (c == "[".code)
      {
        var end:Int = sql.indexOf("]", i + 1);
        i = end < 0 ? sql.length : end + 1;
      }
      else if (c == "?".code)
      {
        var start:Int = i;
        var number:Int = 0;
        i++;
        while (isDigit(charAt(sql, i)))
        {
          number = number * 10 + charAt(sql, i) - "0".code;
          i++;
        }
        if (i == start + 1)
        {
          // A bare `?` takes the next number, and has no name.
          names.push(null);
        }
        else
        {
          // `?NNN` takes number NNN, and names it unless another parameter already has that number and a name.
          while (names.length < number)
          {
            names.push(null);
          }
          if (names[number - 1] == null) names[number - 1] = sql.substring(start, i);
        }
      }
      else if (c == ":".code || c == "@".code || c == "$".code || c == "#".code)
      {
        var start:Int = i;
        i = endOfNamedParameter(sql, i);
        // A name used again keeps its number.
        var name:String = sql.substring(start, i);
        if (names.indexOf(name) < 0) names.push(name);
      }
      else if (isIdChar(c))
      {
        // Identifiers, keywords and numbers. An identifier can contain `$`, which doesn't start a parameter there.
        while (isIdChar(charAt(sql, i)) || (charAt(sql, i) == ".".code && isDigit(c)))
        {
          i++;
        }
      }
      else
      {
        i++;
      }
    }
    return names;
  }

  /**
   * @param start The index of the parameter's prefix (`:`, `@`, `$` or `#`).
   * @return The index after the parameter's name. Includes Tcl-style `::` separators and a `(...)` suffix.
   */
  private static function endOfNamedParameter(sql:String, start:Int):Int
  {
    var i:Int = start + 1;
    var nameLength:Int = 0;
    while (true)
    {
      var c:Int = charAt(sql, i);
      if (isIdChar(c))
      {
        nameLength++;
        i++;
      }
      else if (c == "(".code && nameLength > 0)
      {
        i++;
        while (charAt(sql, i) != 0 && !isSpace(charAt(sql, i)) && charAt(sql, i) != ")".code)
        {
          i++;
        }
        // The statement was prepared, so the `)` is there.
        return i + 1;
      }
      else if (c == ":".code && charAt(sql, i + 1) == ":".code)
      {
        i += 2;
      }
      else
      {
        return i;
      }
    }
  }

  /**
   * @return The UTF-16 code unit at `index`, or 0 past the end. Prepared SQL holds no NUL.
   */
  private static inline function charAt(sql:String, index:Int):Int
  {
    return index < sql.length ? StringTools.fastCodeAt(sql, index) : 0;
  }

  private static inline function isDigit(c:Int):Bool
  {
    return c >= "0".code && c <= "9".code;
  }

  /**
   * SQLite's `IdChar`: letters, digits, `_`, `$`, and every byte of a multi-byte UTF-8 character.
   * A UTF-16 code unit of 0x80 or more is always part of such a character.
   */
  private static inline function isIdChar(c:Int):Bool
  {
    return (c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code) || isDigit(c) || c == "_".code || c == "$".code || c >= 0x80;
  }

  /**
   * SQLite's `sqlite3Isspace`: ASCII space, tab, newline, vertical tab, form feed and carriage return.
   */
  private static inline function isSpace(c:Int):Bool
  {
    return c == " ".code || (c >= 0x09 && c <= 0x0d);
  }
}
#end
