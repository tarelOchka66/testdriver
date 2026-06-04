{$I+}
{$mode objfpc}{$H+}

unit testutils;

interface
uses Classes;

// -------- основные типы данных, переменные, константы и функции -----------

type

// класс для доступа к конфигруационным параметрам
// системные параметры имеют в имени префикс "_"
  TConfig = class(TStringList)
    function confCount:integer; // кол-во конфигурационных параметров
    function confName(i:integer):string; // имя параметра по его номеру (от 0 до confCount-1)
    function confValue(i:integer):string; // значение параметра по его номеру (от 0 до confCount-1)
    function confValue(i:string):string; // значение параметра по его имени
  end;

// методы верификации результата: точно; с отбросом пустых строк, лидирующих и завершающий пробелов
  TVerifyMethod=(vmAcc,vmTrim); 

const
    // константы имен переменных конфигурации
    PLANDIR='plandir'; // каталог для тестовых планов
    CURRENTPLAN='currentplan'; // имя каталога текущего тестового плана
    TESTASTARTER='teststarter'; // путь к runguard или аналогичной утилите
    TESTPROG='testprog'; // имя тестируемого файла
    CONFNAME='confname'; // имя конфигурационного файлв
    MAXMEMORY='mem'; // ограничения по памяти для приложения
    MAXTIME='time'; // ограничения по времени для приложения

var TDPath:ansistring; // абсолютный путь к основному каталогу приложения, заполняется автоматически
    TDConf:ansistring; // абсолютное имя основного конфигурационного файла, заполняется автоматически

function getConfigMain():TConfig; // основной конфиг
function getConfigPlanes():TConfig; // плюс конфиг планов
function getConfigPlane():TConfig;  // плюс конфиг текущего плана
function getConfigTests():TConfig;  // плюс конфиг тестов
function getConfigTest(numTest:integer):TConfig; // плюс конфиг конкретного тестового задания, либо nil
function getCountTests:integer; // количество тестовых заданий

procedure prepareTestEnv(numTest:integer); // копирует тестируемое приложение в каталог тестового окружения
function runTest(numTest:integer):integer; // запускает тест на тестовом примере, размещает результат во временном каталоге
function checkTest(numTest:integer; vm:TVerifyMethod):boolean; // проверяет результат тестирования

// -------- вспомогательные типы данных и функции -----------
type TAnsiStringArray=array of AnsiString;

// запуск программы params через оболочку со стандартным вводом из inData,
// стандартным выводом outData, выводом ошибок errData
// и возвратом кода завершения программы
function runshell(params:string; inData:ansistring; out outData,errData:AnsiString):integer;
function runshell(params:string; inData:ansistring; outData,errData:TStringList):integer;
function runshell(params:string; inData:ansistring; out outData,errData:TAnsiStringArray):integer;
// упрощенный вариант запуска
function runshell(params:string; inData:ansistring=''):integer;

// копирование строки в файл и обратно. В строку переносится весь файл.
function file2String(fName:ansistring):ansistring;
procedure string2File(fName:ansistring; str:ansistring);

// удаляет в каждой строке начальные и завершающие пробелы и табуляции
function trimMultiString(str:ansistring):ansistring;
// Удаляет комментарии из строки
function decommentMultiString(str:ansistring):ansistring;

// считывает конфигурационный файл. Если conf=nil, то создает его (не забывать удалять по окончании работы).
// если нет - использует его.
function readConfig(fName:string; conf:TConfig=nil):TConfig;
// записывает конфигурационный файл
procedure writeConfig(fName:string; conf:TConfig);

//эскейпирует аргумент командной строки
function Q(shellArg:ansiString):ansiString;

implementation
uses Process,strutils,sysutils;

function TConfig.confValue(i:integer):string;
begin
    result:=valueFromIndex[i];
end;

function TConfig.confValue(i:string):string;
begin
    result:=values[i];
end;

function TConfig.confCount:integer;
begin
    result:=count;
end;

function TConfig.confName(i:integer):string;
begin
    result:=names[i];
end;

var
   ConfigMain:TConfig=nil;
   ConfigPlanes:TConfig=nil;
   ConfigPlane:TConfig=nil;
   ConfigTests:TConfig=nil;
   ConfigTest:array of TConfig=nil;

const nE:set of char=['a'..'z','A'..'Z','0'..'9',',','.','_','+',':','@','%','/','-'];
function Q(shellArg:ansiString):ansiString;
 var i:integer;
begin
  result:='';
  for i:=1 to length(shellArg) do begin
      if not(shellArg[i] in ne) then result+='\';
      result+=shellArg[i];
  end;
end;


function getConfigMain():TConfig;
begin
 if configmain<>nil then exit(configmain);
 result:=readconfig(TDConf);
 configMain:=result;
 result.values['_dirmain']:=TDPath;
 result.values['_dirtestenv']:=result.values['_dirmain']+'testenv/';
 result.values['_dirtmp']:=result.values['_dirmain']+'tmp/';

end;

function getConfigPlanes():TConfig;
  var ConF:ansistring;
begin
 if configPlanes<>nil then exit(configPlanes);
 result:=getConfigMain();
 conf:=result.values['_dirmain']+result.Values[PLANDIR]+'/';
 result:=readconfig(conf+result.Values[CONFNAME],result);
 configPlanes:=result;
 result.values['_dirplanes']:=conf;
end;

function getConfigPlane():TConfig;
var ConF:ansistring;
begin
 if configPlane<>nil then exit(configPlane);
 result:=getConfigPlanes();
 conf:=result.values['_dirplanes']+result.Values[CURRENTPLAN]+'/';
 result:=readconfig(conf+result.Values[CONFNAME],result);
 configPlane:=result;
 result.values['_dirplane']:=conf;
end;

function getConfigTests():TConfig;
var ConF:ansistring;
begin
 if configTests<>nil then exit(configTests);
 result:=getConfigPlane();
 conf:=result.values['_dirplane']+'tests/';
 result:=readconfig(conf+result.Values[CONFNAME],result);
 configTests:=result;
 result.values['_dirtests']:=conf;
end;

function getConfigTest(numTest:integer):TConfig;
begin
   if getCountTests=0 then exit(nil);
   if NumTest>=length(ConfigTest) then exit(nil);
   result:=configTest[numTest];
end;

function getCountTests:integer;
var dir,s:ansistring;
    odirs:TAnsiStringArray=nil;
    edirs:TAnsiStringArray=nil;
    i:integer;
    cnf:TConfig;
begin
  if length(ConfigTest)=0 then begin
      cnf:=getConfigTests();
      dir:=cnf.Values['_dirtests'];
      s:='ls -1 -d '+q(dir)+'*/';
     // writeln(s);
      if runshell(s,'',odirs,edirs)<>0 then exit(0);
      s:=cnf.text;
      setLength(ConfigTest,length(odirs));
      for i:=0 to length(odirs)-1 do begin
          dir:=odirs[i];
          cnf:=TConfig.Create;
          cnf.Text:=s;
          cnf:=readconfig(dir+cnf.Values[CONFNAME],cnf);
          configTest[i]:=cnf;
          cnf.values['_numtest']:=inttostr(i);
          cnf.values['_dirtest']:=dir;
      end;
  end;
  result:=length(ConfigTest);
end;

procedure prepareTestEnv(numTest: integer);
 var cnf:TConfig;
     testenv,from,tmp:ansistring;
begin
   cnf:=getConfigTest(numTest);
   testenv:=cnf.values['_dirtestenv'];
   if pos('testenv',testenv)=0 then begin
       writeln('Тестовое окружение опасно расположено: ',testenv);
       halt(1);
   end;
   tmp:=cnf.values['_dirtmp'];
   if pos('tmp',tmp)=0 then begin
       writeln('Временный каталог опасно расположен: ',tmp);
       halt(1);
   end;

   runshell('rm -f '+q(testenv)+'*');
   runshell('rm -f '+q(tmp)+'*');
   from:=cnf.values['_dirplane']+'testprog/';
   runshell('cp -r '+q(from)+'* '+q(testenv));
end;

function runTest(numTest: integer): integer;
var cnf:TConfig;
    s,tmpfile,inFile:ansistring;
    teststarter:ansistring='';
    memtime:ansistring='';
begin
  cnf:=getConfigTest(numTest);
  SetCurrentDir(cnf.Values['_dirtestenv']);
  s:=cnf.Values['mem'];
  if s<>'' then memtime:=' -m'+s;
  s:=cnf.Values['time'];
  if s<>'' then memtime+=' -t'+s;
  s:=cnf.Values['teststarter'];
  if s<>'' then teststarter:=q(TDPath+s)+memtime;
  tmpfile:=q(TDPath+'tmp/result');
  inFile:=q(cnf.values['_dirtest']+'in.txt');
  teststarter+=' ./'+cnf.Values['testprog']+'<'+inFile+' >'+tmpfile;
  result:=runshell(teststarter);
  SetCurrentDir(cnf.Values['_dirmain']);
end;

function checkTest(numTest: integer; vm: TVerifyMethod): boolean;
var cnf:TConfig;
    tmpfile,outFile:ansistring;
begin
  cnf:=getConfigTest(numTest);
  tmpfile:=file2string(TDPath+'tmp/result');
  outFile:=file2string(cnf.values['_dirtest']+'out.txt');
  if vm=vmTrim then begin
     tmpfile:=trimMultiString(tmpFile);
     outfile:=trimMultiString(outFile);
  end;
  result:=tmpfile=outfile;
end;

function __realpath(__name:Pchar; __resolved:Pchar):Pchar;cdecl;external 'c' name 'realpath';

function realpath(fName:ansistring):ansistring;
const
  BUF_SIZE = 4096;
var
  Buffer       : array[0..BUF_SIZE] of char;
 begin
    fillChar(Buffer,BUF_SIZE,#0);
    __realpath(pchar(fName),pchar(@buffer));
    result:=pchar(@buffer);
 end;


function readConfig(fName:string; conf:TConfig=nil):TConfig;
    var i:integer=0;
begin
    result:=TConfig.Create;
    if conf=nil then conf:=TConfig.Create;
    result.text:=trimMultiString(decommentMultiString(file2string(fName)));
    for i:=0 to result.count-1 do
        if result.names[i]<>'' then begin
           conf.Values[result.names[i]]:=result.ValueFromIndex[i];
        end;
    result.free;
    result:=conf;
end;

procedure writeConfig(fName: string; conf: TConfig);
begin
  conf.SaveToFile(fname);
end;

function decommentMultiString(str:ansistring):ansistring;
    var strList:TConfig=nil;
        s:ansistring;i:integer;
begin
    strList:=TConfig.Create();
    strList.text:=str;
    result:='';
    for str in strlist do begin
        i:=pos('//',str);
        if i=0 then s:=str
        else s:=copy(str,1,i-1);
        result+=s+#10;
    end;
    strList.Free;
end;

function trimMultiString(str:ansistring):ansistring;
    var strList:TConfig=nil;
        s:ansistring;
begin
    strList:=TConfig.Create();
    strList.text:=str;
    result:='';
    for str in strlist do begin
        s:=trimSet(str,[' ',#9]);
        if s='' then continue;
        result+=s+#10;
    end;
    strList.Free;
end;

function file2String(fName:ansistring):ansistring;
    var f:file;
begin
    if not fileExists(fname) then exit('');
    Assign(f,fName);
    reset(f,1);
    setLength(result,filesize(f));
    blockread(f,result[1],filesize(f));
    close(f);
end;

procedure string2File(fName:ansistring; str:ansistring);
    var f:file; count:integer;
begin
    Assign(f,fName);
    rewrite(f,1);
    blockwrite(f,str[1],length(str),count);
    writeln(count);
    close(f);
end;

function runshell(params:string; inData:ansistring=''):integer;
 var outData:AnsiString='';
 var errData:AnsiString='';
begin
    result:=runshell(params,inData,outData,errData);
end;

function runshell(params: string; inData: ansistring; outData,
  errData: TStringList): integer;
 var
    oData:AnsiString='';
    eData:AnsiString='';
begin
    if not assigned(outData) or not assigned(errData) then exit(-1);
    result:=runshell(params,inData,oData,eData);
    outData.text:=oData;
    errData.text:=eData;
end;

function runshell(params:string; inData:ansistring; out outData,errData:TAnsiStringArray):integer;
 var i:integer;
    oData:TConfig=nil;
    eData:TConfig=nil;
begin
 try
    oData:=TConfig.Create;
    eData:=TConfig.Create;
    result:=runshell(params,inData,oData,eData);
    setLength(outData,oData.count);
    for i:=0 to oData.count-1 do outData[i]:=oData[i];
    setLength(errData,eData.count);
    for i:=0 to eData.count-1 do errData[i]:=eData[i];
 finally
    oData.Free;
    eData.Free;
 end;
end;


function runshell(params:string; inData:ansistring; out outData,errData:AnsiString):integer;
const
  BUF_SIZE = 4096;
var
  AProcess     : TProcess=nil;
  OStream : TStringStream=nil;
  EStream : TStringStream=nil;
  BytesRead    : longint;
  Buffer       : array[1..BUF_SIZE] of byte;
begin
 try
  AProcess := TProcess.Create(nil);
  AProcess.Executable := '/bin/bash';
  AProcess.Parameters.Add('-c');
  AProcess.Parameters.Add(params);
  AProcess.Options := [poUsePipes];
  AProcess.Execute;
  OStream := TStringStream.Create;
  EStream := TStringStream.Create;

  if (inData<>'') then AProcess.Input.Write(inData[1], length(inData));
  AProcess.CloseInput;

  repeat
    BytesRead := AProcess.Output.Read(Buffer, BUF_SIZE);
    OStream.Write(Buffer, BytesRead)
  until BytesRead = 0;

  repeat
    BytesRead := AProcess.StdErr.Read(Buffer, BUF_SIZE);
    EStream.Write(Buffer, BytesRead)
  until BytesRead = 0;

  AProcess.WaitOnExit;
  result:=AProcess.ExitStatus;//Code;

  outData:=OStream.DataString;
  errData:=EStream.DataString;
 finally
  OStream.Free;
  EStream.Free;
  AProcess.Free;
 end;
end;

begin
    TDPath:=realpath(extractFilePath(paramstr(0))+'..')+'/';
    TDConf:=TDPath+'testdriver.conf';
    if not fileExists(TDConf) then begin
        writeln(stdErr,'Критическая ошибка - не найден файл конфигурации '+TDConf);
        writeln(stdErr,'Он должен находиться в родительском каталоге');
        halt(1);
    end;
end.

