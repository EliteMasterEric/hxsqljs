package;

import sqlite.SQLite;
import utest.ui.common.HeaderDisplayMode;
import utest.ui.Report;
import utest.Runner;
import cases.*;
import regression.*;

class TestAll
{
  public static function main()
  {
    // SQLite must be loaded before any test opens a database.
    SQLite.init().then(_ -> run(), error -> {
      trace('SQLite.init() failed: $error');
      js.Syntax.code("process.exitCode = 1");
    });
  }

  static function run()
  {
    var runner = new Runner();

    runner.addCase(new TestQuery());
    runner.addCase(new TestPreparedQuery());
    runner.addCase(new TestInsert());
    runner.addCase(new TestPreparedInsert());
    runner.addCase(new TestInnerJoin());
    runner.addCase(new TestPreparedInnerJoin());
    runner.addCase(new TestBlob());
    runner.addCase(new TestPreparedBlob());
    runner.addCase(new TestTypes());
    runner.addCase(new TestStatementReuse());
    runner.addCase(new TestErrors());
    runner.addCase(new TestConnection());
    runner.addCase(new TestErrorCodes());
    runner.addCase(new TestUnicode());
    runner.addCase(new TestStatementLifecycle());
    runner.addCase(new TestSerialize());
    runner.addCase(new TestExec());
    runner.addCase(new TestTransaction());
    runner.addCase(new TestIntrospection());
    runner.addCase(new TestNamedParameters());
    runner.addCase(new TestRuntimeBind());
    runner.addCase(new TestBindJson());
    runner.addCase(new TestBindAllByName());
    runner.addCase(new TestBindChecks());
    runner.addCase(new TestBindObject());
    runner.addCase(new TestParameterParsing());

    runner.addCase(new TestUseAfterClose());
    runner.addCase(new TestNoTruncation());
    runner.addCase(new TestReturnCodes());
    runner.addCase(new TestPrepareTrailingText());
    runner.addCase(new TestBindBytes());
    runner.addCase(new TestQueryErrors());
    runner.addCase(new TestUnclosedDatabase());
    runner.addCase(new TestNullBind());
    runner.addCase(new TestExecuteStatementRows());
    runner.addCase(new TestExecuteWithoutReset());
    runner.addCase(new TestStaleIterator());
    runner.addCase(new TestSchemaChange());
    runner.addCase(new TestStepErrorFlag());
    runner.addCase(new TestPrepareNul());
    runner.addCase(new TestDuplicateColumnNames());
    runner.addCase(new TestNullableNumberBind());
    runner.addCase(new TestJsonLossyValues());

    Report.create(runner, SuccessResultsDisplayMode.AlwaysShowSuccessResults, HeaderDisplayMode.NeverShowHeader);
    runner.run();
  }
}
