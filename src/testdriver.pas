{$mode objfpc}{$H+}

uses testutils,classes,sysutils;
 var
     i:integer;
     baseconf:TConfig;
begin
    prepareTestEnv(0);
    writeln(runtest(0));
    writeln(checktest(0,vmTrim));
end.
