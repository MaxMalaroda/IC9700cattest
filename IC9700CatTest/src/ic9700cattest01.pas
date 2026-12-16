unit ic9700cattest01;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  ComCtrls, indLCDDisplay, Sensors, indGnouMeter, A3nalogGauge, lNetComponents,
  lNet;



const sock_buffer_size = 256;

      com_buffer_size = 1024;



type
  t_civ_msg = packed record
               head1:byte;
               head2:byte;
               addr_dst:byte; // $A2
               addr_src:byte; // $E0
               cmd_code:byte;
               cmd_subcode:byte;
               payload:array [0..1023] of byte;
  end;

  t_freq_bcd = packed array [0..4] of byte;
  p_freq_bcd = ^t_freq_bcd;
  t_param_2 = packed array [0..1] of byte;

  t_civ_1a07_block = packed record
                freq:packed array[0..4] of byte;
                mode:packed array[0..1] of byte;
                datamode:byte;
                tone:byte;
                digsql:byte;
                reptonefreq:packed array[0..2] of byte;
                tonefreq:packed array[0..2] of byte;
                dtcscode:packed array[0..2] of byte;
                dvsquelch:byte;
                UR,R1,R2:packed array[0..7] of byte;

  end;

  t_civ_1a07 = packed record
                head1:byte;
                head2:byte;
                addr_dst:byte; // $A2
                addr_src:byte; // $E0
                cmd_code:byte;
                cmd_subcode:byte;

                satnum:packed array[0..1] of byte;
                rx,tx:t_civ_1a07_block;
                satname:packed array[0..15] of char;

                tail:byte;
  end;


  t_sock_buffer = record
                   aSock: TLSocket;
                   opcode : integer;
                   parameter : integer;
  end;

  t_op_mode = (op_normal,op_sat,op_split,op_invalid);



  t_bufarray = array [0..1023] of byte;
  { TForm1 }

  TForm1 = class(TForm)
    cb_txprm: TCheckBox;
    meter_alc: TA3nalogGauge;
    meter_swr: TA3nalogGauge;
    meter_pwr: TA3nalogGauge;
    bt_connect: TButton;
    bt_RX: TButton;
    cb_port: TComboBox;
    e_opmode: TEdit;
    e_resp: TEdit;
    GroupBox1: TGroupBox;
    g_txparm: TGroupBox;
    tcp1: TLTCPComponent;
    Timer1: TTimer;
    procedure bt_connectClick(Sender: TObject);
    procedure bt_RXClick(Sender: TObject);
    procedure cb_txprmChange(Sender: TObject);
    procedure cb_portDropDown(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure tcp1Accept(aSocket: TLSocket);
    procedure tcp1Disconnect(aSocket: TLSocket);
    procedure tcp1Receive(aSocket: TLSocket);
    procedure Timer1Timer(Sender: TObject);
  private
    conta:integer;

    dsp_op_mode:t_op_mode;

    procedure hamlib_add_opcode(opc:integer;s:TLSocket;parm:integer);
    procedure process_line(aSocket:TLSocket;z:string);
    procedure release_radio;
    procedure load_settings;
    procedure save_com_port;
  public
    procedure deliver_replies;      // main thread: replies, messages and meters
  end;


  Type
    THamlibThread = class(TThread)   // thread for hamlib command processing
    private

    protected
      procedure Execute; override;
    public
      Constructor Create(CreateSuspended : boolean);
    end;

    TserThread = class(TThread)    // thread for serial communication processing
    private

    protected
      procedure Execute; override;
    public
      Constructor Create(CreateSuspended : boolean);
    end;

const   d_op_mode : array[op_normal..op_invalid] of string =
                ('SIMPLEX','DUPLEX','SPLIT','***');

var
  Form1: TForm1;

implementation

{$R *.lfm}

{ TForm1 }

uses windows, mmsystem, SyncObjs, IniFiles, LazSynaSer, serial,  LCLType, LCLIntf;

const preamble : string ='{"model":"IC-9700","cross_band_split":false,"simplex":{"when_receiving":["read_rx_frequency","read_rx_mode","read_ptt","write_rx_frequency","write_rx_mode","write_ptt_off","write_ptt_on","write_ctcss_tone","enable_ctcss","disable_ctcss"],"when_transmitting":["read_tx_frequency","read_tx_mode","read_ptt","write_tx_frequency","write_tx_mode","write_ptt_off","write_ptt_on","write_ctcss_tone","enable_ctcss","disable_ctcss"],"when_setting_up":["setup","read_rx_frequency","read_rx_mode","read_ptt","write_rx_frequency","write_rx_mode","write_ptt_off","write_ptt_on","write_ctcss_tone","enable_ctcss","disable_ctcss"]},"split":{"when_receiving":["read_rx_frequency","read_tx_frequency","read_rx_mode","read_tx_mode","read_ptt","write_rx_frequency","write_tx_frequency","write_rx_mode","write_tx_mode","write_ptt_off","write_ptt_on"],"when_transmitting":["read_rx_frequency","read_tx_frequency","read_rx_mode","read_tx_mode","read_ptt","write_rx_frequency","write_tx_frequency","write_rx_mode","write_tx_mode","write_ptt_off","write_ptt_on"],"when_setting_up":["setup","read_rx_frequency","read_tx_frequency","read_rx_mode","read_tx_mode","read_ptt","write_rx_frequency","write_tx_frequency","write_rx_mode","write_tx_mode","write_ptt_off","write_ptt_on"]},"duplex":{"when_receiving":["read_rx_frequency","read_tx_frequency","read_rx_mode","read_tx_mode","read_ptt","write_rx_frequency","write_tx_frequency","write_rx_mode","write_tx_mode","write_ptt_off","write_ptt_on","write_ctcss_tone","enable_ctcss","disable_ctcss"],"when_transmitting":["read_rx_frequency","read_tx_frequency","read_rx_mode","read_tx_mode","read_ptt","write_rx_frequency","write_tx_frequency","write_rx_mode","write_tx_mode","write_ptt_off","write_ptt_on","write_ctcss_tone","enable_ctcss","disable_ctcss"],"when_setting_up":["setup","read_rx_frequency","read_tx_frequency","read_rx_mode","read_tx_mode","read_ptt","write_rx_frequency","write_tx_frequency","write_rx_mode","write_tx_mode","write_ptt_off","write_ptt_on","write_ctcss_tone","enable_ctcss","disable_ctcss"]}}';

var
     rx_civ_msg : t_civ_msg;
     rx_civ_ptr : integer;
     rx_civ_sts : byte;


     rx_buffer : array [0..com_buffer_size-1] of byte;
     rx_wr_ptr,rx_rd_ptr:integer;


     civ_1a07 : t_civ_1a07;
     civ_buf : t_civ_msg;


     hamlibsts,catstatus,catreturn1,catreturn2,sub_frequency,main_frequency,
       sub_mode,main_mode: integer;

     hamlib_timeout:qword;
     agg_mem:boolean;


     cicli,point:integer;

     sock_buffer : array [0..sock_buffer_size-1] of t_sock_buffer;
     sock_buffer_wr_ptr,sock_buffer_rd_ptr:integer;


     // ls1: TLazSerial;
     ls1_status:boolean;
     serial_handler : longint;

     hamlib_thread:THamlibThread;
     ser_thread:TserThread;

     ptt_on : boolean;
     op_mode : t_op_mode;

     // settings, read from ic9700cattest.ini
     chn_num  : integer = 99;       // satellite memory channel used by the program
     civ_addr : byte = $A2;         // CI-V address of the radio
     tcp_port : integer = 4532;

     cat_cs   : SyncObjs.TCriticalSection;   // held by the CAT thread while it works
     queue_cs : SyncObjs.TCriticalSection;   // protects the sockets in sock_buffer and the list replies
     work_event : TEvent;           // wakes the CAT thread: new command or serial data
     replies  : TStringList;        // text to send, Objects = socket (nil = message field)
     rx_lines : TStringList;        // incomplete lines, Objects = socket (main thread only)
     cmd_taken : boolean;           // main thread only

     meter_pos : array[0..2] of single;
     meter_new,meter_pending : boolean;

     pend_main,pend_sub : integer;  // frequencies being written, stored after the radio accepts them
     sub_known : boolean;           // the radio is known to have sub_frequency on SUB
     sub_selected : boolean;        // SUB was selected and MAIN not yet selected again
     main_retry_at : qword;
     mem_retry : integer;
     sat_next : integer;
     ptt_by_cat : boolean;          // TX was started by a client...
     ptt_sock : TLSocket;           // ...this one
     com_lost : boolean;

     tone_hhz : integer;
     tone_enabled : boolean;


function mode_to_str(m:integer):string;
     var mx : integer;
         digi : boolean;
         z:string;
     begin
      z:='***';

      mx:=m;
      digi:=false;
      if mx>99 then
       begin
        mx:=mx mod 100;
        digi:=true
       end;

      case mx of
           0:z:='LSB';
           1:z:='USB';
           2:z:='AM';
           3:z:='CW';
           4:z:='RTTY';
           5:z:='FM';
           7:z:='CW-R';
           8:z:='RTTY-R';
          17:z:='DV';
          22:z:='DD';
      end;

      if digi then z:=z+'_D';

      mode_to_str:=z

     end;

function str_to_mode(w:string):integer;
     var x : integer;
         z:string;
     begin
      x:=-1;
      z:=UpperCase(w);
      if z='LSB'    then x:=0;
      if z='USB'    then x:=1;
      if z='AM'     then x:=2;
      if z='CW'     then x:=3;
      if z='RTTY'   then x:=4;
      if z='FM'     then x:=5;
      if z='CW-R'   then x:=7;
      if z='RTTY-R' then x:=8;
      if z='DV'     then x:=17;
      if z='DD'     then x:=22;

      if z='LSB_D'  then x:=100;
      if z='USB_D'  then x:=101;
      if z='FM_D'   then x:=105;


      str_to_mode:=x;
     end;

function bcd_to_int(bcdbuf:p_freq_bcd;size:integer):integer;

// 70 99 29 44 01  -> 144299970

var sum,k:integer;

begin
 sum:=0;
 for k:=(size-1) downto 0 do
  begin
    sum:=sum * 10 +  (bcdbuf^[k] shr 4) ;
    sum:=sum * 10 +  (bcdbuf^[k] and $0f) ;

  end;
 bcd_to_int:=sum;
end;

function bcd_to_int_rev(bcdbuf:p_freq_bcd;size:integer):integer;

// 12 34  -> 1234

var sum,k:integer;

begin
 sum:=0;
 for k:=0 to (size-1) do
  begin
    sum:=sum * 10 +  (bcdbuf^[k] shr 4) ;
    sum:=sum * 10 +  (bcdbuf^[k] and $0f) ;

  end;
 bcd_to_int_rev:=sum;
end;


procedure int_to_bcd(bcdbuf:p_freq_bcd;nn,size:integer);
var w,k:integer;
begin
 if size>5 then exit;
 w:=nn;
 for k:=0 to (size-1) do
  begin
    bcdbuf^[k]:=(w mod 10);
    w:=w div 10;
    bcdbuf^[k]:=bcdbuf^[k] or ((w mod 10) shl 4);
    w:=w div 10;
  end;
end;

procedure int_to_bcd_tone(bcdbuf:p_freq_bcd;nn,size:integer);
var w,k:integer;
begin
 if size>5 then exit;
 w:=nn;
 for k:=(size-1) downto 0 do
  begin
    bcdbuf^[k]:=(w mod 10);
    w:=w div 10;
    bcdbuf^[k]:=bcdbuf^[k] or ((w mod 10) shl 4);
    w:=w div 10;
  end;
end;


function band_of(f:integer):integer;      // PDF p. 15: 144, 430 and 1200 MHz bands
begin
 if f<200000000 then band_of:=1 else
 if f<1000000000 then band_of:=2
                 else band_of:=3;
end;

function valid_frequency(f:int64):boolean;   // PDF p. 15
begin
 valid_frequency:=((f>=144000000) and (f<=148000000)) or
                  ((f>=430000000) and (f<=450000000)) or
                  ((f>=1240000000) and (f<=1300000000));
end;

procedure civ_prepare_1a07(chn,main_f,sub_f:integer);
const band_chr : array[1..3] of char = ('V','U','L');
begin

  civ_1a07.head1:=$FE;
  civ_1a07.head2:=$FE;
  civ_1a07.tail:=$FD;

  civ_1a07.addr_dst:=civ_addr;
  civ_1a07.addr_src:=$E0;

  civ_1a07.cmd_code:=$1A;
  civ_1a07.cmd_subcode:=$07;

  civ_1a07.satnum[0]:=0;


  // civ_1a07.satnum[1]:=$99;
  int_to_bcd(@civ_1a07.satnum[1],chn,1);


  int_to_bcd(@civ_1a07.rx.freq,main_f,5);  // frequenza

  int_to_bcd(p_freq_bcd(@civ_1a07.rx.mode[0]),main_mode mod 100,1);
  civ_1a07.rx.mode[1]:=$01; // FIL1

  civ_1a07.rx.datamode:=$00;
  if main_mode>99 then civ_1a07.rx.datamode:=$01; // data
  civ_1a07.rx.tone:=$00; // tone
  civ_1a07.rx.digsql:=$00; // dig sql

  int_to_bcd_tone(p_freq_bcd(@civ_1a07.rx.reptonefreq[0]),tone_hhz,3);


  int_to_bcd_tone(p_freq_bcd(@civ_1a07.rx.tonefreq[0]),tone_hhz,3);

  civ_1a07.rx.dtcscode[0]:=$11;
  civ_1a07.rx.dtcscode[1]:=$00;
  civ_1a07.rx.dtcscode[2]:=$25;
  civ_1a07.rx.dvsquelch:=$00;
  fillchar(civ_1a07.rx.UR,8,$20);
  fillchar(civ_1a07.rx.R1,8,$20);
  fillchar(civ_1a07.rx.R2,8,$20);

  civ_1a07.tx:=civ_1a07.rx;


  int_to_bcd(@civ_1a07.tx.freq,sub_f,5);  // frequenza
  int_to_bcd(p_freq_bcd(@civ_1a07.tx.mode[0]),sub_mode mod 100,1);
  civ_1a07.tx.datamode:=$00;
  if sub_mode>99 then civ_1a07.tx.datamode:=$01; // data


  if tone_enabled and ((sub_mode mod 100)=5) then civ_1a07.tx.tone:=$01
                  else civ_1a07.tx.tone:=$00;
  // if (sub_mode mod 100)=5 then   civ_1a07.tx.tone:=$01;



  fillchar(civ_1a07.satname,16,$20);

  civ_1a07.satname[0]:='R';
  civ_1a07.satname[1]:='=';
  civ_1a07.satname[2]:=band_chr[band_of(main_f)];
  civ_1a07.satname[4]:='T';
  civ_1a07.satname[5]:='=';
  civ_1a07.satname[6]:=band_chr[band_of(sub_f)];

end;

constructor THamlibThread.Create(CreateSuspended : boolean);
begin
  inherited Create(CreateSuspended);
  FreeOnTerminate := False;       // stopped and freed in FormDestroy
end;

constructor TserThread.Create(CreateSuspended : boolean);
begin
  inherited Create(CreateSuspended);
  FreeOnTerminate := False;       // stopped and freed in FormDestroy
end;


procedure writelog(lg:string);
begin
  // form1.memo1.Lines.Add(lg);
end;



procedure TForm1.load_settings;
var ini:TIniFile;
    fn:string;
    k:integer;
begin
  fn:=ChangeFileExt(Application.ExeName,'.ini');
  try
   ini:=TIniFile.Create(fn);
   try
    if not FileExists(fn) then
     begin                           // first start: write the defaults
      ini.WriteInteger('Radio','SatelliteMemoryChannel',chn_num);
      ini.WriteString('Radio','CIVAddress',IntToHex(civ_addr,2));
      ini.WriteString('Radio','ComPort','');
      ini.WriteInteger('Server','TcpPort',tcp_port);
     end;
    cb_port.Text:=trim(ini.ReadString('Radio','ComPort',''));
    k:=ini.ReadInteger('Radio','SatelliteMemoryChannel',chn_num);
    if (k>=1) and (k<=99) then chn_num:=k;
    k:=StrToIntDef('$'+ini.ReadString('Radio','CIVAddress','A2'),$A2);
    if (k>=$01) and (k<=$DF) then civ_addr:=k;
    k:=ini.ReadInteger('Server','TcpPort',tcp_port);
    if (k>=1) and (k<=65535) then tcp_port:=k;
   finally
    ini.Free;
   end;
  except
   // file not readable or folder not writable: keep the defaults
  end;
end;

// remembers the COM port for the next start
procedure TForm1.save_com_port;
var ini:TIniFile;
begin
  try
   ini:=TIniFile.Create(ChangeFileExt(Application.ExeName,'.ini'));
   try
    if ini.ReadString('Radio','ComPort','')<>cb_port.Text then
     ini.WriteString('Radio','ComPort',cb_port.Text);
   finally
    ini.Free;
   end;
  except
   // folder not writable: the port is not remembered
  end;
end;

procedure TForm1.FormCreate(Sender: TObject);
begin
  cb_port.Items.commatext := GetSerialPortNames;
  conta:=0;
  dsp_op_mode:=op_invalid;

  load_settings;

  timeBeginPeriod(1);              // 1 ms timers: needed by the 1 ms pause of the serial thread

  if not tcp1.Listen(tcp_port) then
   application.MessageBox(pchar('TCP port '+inttostr(tcp_port)+' cannot be opened. '+
     'Another program (rigctld, skycatd or a second copy of this one) may be using it.'+
     lineending+'SkyRoof will not be able to connect.'),'ERROR',MB_ICONEXCLAMATION);
end;

procedure TForm1.FormDestroy(Sender: TObject);
begin
  Timer1.Enabled:=false;
  hamlib_thread.Terminate;
  work_event.SetEvent;
  hamlib_thread.WaitFor;
  if ls1_status then release_radio;
  ser_thread.Terminate;
  ser_thread.WaitFor;
  if ls1_status then
   begin
    ls1_status:=false;
    SerClose(serial_handler);
   end;
  TThread.RemoveQueuedEvents(hamlib_thread);
  hamlib_thread.Free;
  ser_thread.Free;
  timeEndPeriod(1);
end;

procedure TForm1.cb_portDropDown(Sender: TObject);
var w:string;
begin
  w:=cb_port.Text;
  cb_port.Items.commatext := GetSerialPortNames;
  cb_port.Text:=w;
end;

// called by the CAT thread: the main thread does the sending
procedure hamlib_response(aSock:TLSocket;msg:string);
begin
 queue_cs.Enter;
 try
  replies.AddObject(msg,aSock);
 finally
  queue_cs.Leave;
 end;
 TThread.Queue(hamlib_thread,@form1.deliver_replies);
end;

// reply to the command in progress
procedure hamlib_answer(msg:string);
begin
 queue_cs.Enter;                    // tcp1Disconnect clears aSock
 try
  hamlib_response(sock_buffer[sock_buffer_rd_ptr].aSock,msg);
 finally
  queue_cs.Leave;
 end;
end;

procedure TForm1.deliver_replies;
var s:TLSocket;
    msg:string;
    more:boolean;
begin
 repeat
  s:=nil;
  msg:='';
  queue_cs.Enter;
  try
   more:=replies.Count>0;
   if more then
    begin
     msg:=replies[0];
     s:=TLSocket(replies.Objects[0]);
     replies.Delete(0);
    end;
  finally
   queue_cs.Leave;
  end;
  if more then
   begin
    if s=nil then e_resp.Text:=msg else
     begin
      s.SendMessage(msg+lf);
      if s.ConnectionStatus<>scConnected then tcp1Disconnect(s);
     end;
   end;
 until not more;

 if meter_new then
  begin
   meter_new:=false;
   meter_pwr.Position:=meter_pos[0];
   meter_swr.Position:=meter_pos[1];
   meter_alc.Position:=meter_pos[2];
  end;
end;

procedure aggvalue(st,val : integer);
var x:single;
begin
 x:=val;
 case st of
     5052 : begin  // pwr: 0143=50%, 0213=100% (PDF p. 4)
         if x<=143 then x:=(x/143)/2 else x:=(x-143)/(213-143)*0.5 + 0.5;
         if x>1 then x:=1;
         meter_pos[0]:=x*100;
     end;
     5055 : begin  // swr
         if x<=48 then x:=(x/48)*1.5  else
         if x<=80 then x:=1.5 + (x-48)/(80-48)*0.5
                  else x:=2 + (x-80)/(120-80);
         meter_pos[1]:=x * 10;
     end;
     5058 : begin  // alc
         if x<=120 then x:=(x/120)*0.5
                  else  x:=0.5 + (x-120)/(255-120);
         meter_pos[2]:=x * 100;
         meter_new:=true;
         TThread.Queue(hamlib_thread,@form1.deliver_replies);
     end;
 end;
end;

function ls1Active:boolean; forward;

// removes the finished command from the queue
procedure hamlib_done;
begin
 if sock_buffer[sock_buffer_rd_ptr].opcode=5050 then meter_pending:=false;
 catstatus:=0;catreturn1:=0;catreturn2:=0;
 hamlib_timeout:=0;
 sock_buffer_rd_ptr:=(sock_buffer_rd_ptr+1) mod sock_buffer_size;
end;

procedure hamlib_process;
var completed : boolean;
    zz:string;
begin

 point:=100;

 // a sequence that selected SUB was refused or timed out: select MAIN again first
 if sub_selected and ls1Active then
  begin
   if (catstatus=0) and (GetTickCount64>=main_retry_at) then
    begin
     catstatus:=5110;
     hamlib_timeout:=GetTickCount64 + 500;
    end;
   if (catstatus=5110) or (catstatus=5111) then
    begin
     if GetTickCount64>hamlib_timeout then
      begin
       catstatus:=0;
       main_retry_at:=GetTickCount64 + 2000;
      end else exit;
    end;
  end;

  if sock_buffer_wr_ptr<>sock_buffer_rd_ptr then
   begin
    completed:=false;


    if catstatus>0 then
     begin
      if (hamlib_timeout>0) and (GetTickCount64>hamlib_timeout) then
       begin
        hamlib_answer('RPRT -5');       // no answer from the radio
        sub_known:=false;
        hamlib_done;
        exit
       end;

     end;


    if catstatus>9900 then
     begin
      case catstatus of
       9998:begin
         hamlib_answer('RPRT 0');
         hamlib_done;
         exit;
       end;
       9999:begin
         hamlib_answer('RPRT -9');      // refused by the radio
         sub_known:=false;
         hamlib_done;
         exit
       end;
      end;
     end else
    with sock_buffer[sock_buffer_rd_ptr] do
     begin
       case opcode of
         10 : begin               // request preamble

               hamlib_answer(preamble);
               completed:=true;
         end;
         20 : case catstatus of   // DUPLEX
               0:begin
                  catstatus:=20;
                  hamlib_timeout:=GetTickCount64 + 500;
               end
         end;


         30 : case catstatus of    // SIMPLEX
                    0:begin
                       catstatus:=30;
                       hamlib_timeout:=GetTickCount64 + 500;
                    end
         end;

         40 : case catstatus of      // read frequency
               0 : begin
                 catstatus:=40;
                 hamlib_timeout:=GetTickCount64 + 500;
               end;
               42 : begin
                 hamlib_answer(inttostr(parameter));
                 catstatus:=0;
                 completed:=true;
               end;
          end;

          50 : case catstatus of
               0 : begin
                    catstatus:=50;
                    hamlib_timeout:=GetTickCount64 + 500;
                   end;
          end;



          70 : case catstatus of
                0 : begin

                     catstatus:=70;
                     mem_retry:=0;
                     hamlib_timeout:=GetTickCount64 + 1000;
                end;
          end;

          80 : case catstatus of
               0:begin
                 catstatus:=80;
                 hamlib_timeout:=GetTickCount64 + 500;
               end;
          end;

          90 : case catstatus of
               0:begin
                 catstatus:=90;
                 hamlib_timeout:=GetTickCount64 + 500;
               end;
          end;

          100 : case catstatus of
               0:begin
                 catstatus:=100;
                 hamlib_timeout:=GetTickCount64 + 500;
               end;
               102 : begin
                 hamlib_answer(inttostr(parameter));
                 ptt_on:=parameter>0;
                 if not ptt_on then ptt_by_cat:=false;
                 catstatus:=0;
                 completed:=true;
               end;


          end;
         110 : case catstatus of
               0:begin
                 catstatus:=110;
                 hamlib_timeout:=GetTickCount64 + 500;
               end;
          end;

        120 : case catstatus of   // SPLIT
             0:begin
                  catstatus:=120;
                  hamlib_timeout:=GetTickCount64 + 500;
               end
         end;

        130 : case catstatus of   // SPLIT
             0:begin
                  catstatus:=130;
                  hamlib_timeout:=GetTickCount64 + 500;
               end
         end;


        160 : begin
              hamlib_answer(inttostr(sub_frequency));
             completed:=true;
        end;


         1000 : case catstatus of
               0:begin
                 catstatus:=1000;
                 hamlib_timeout:=GetTickCount64 + 500;
               end;
          end;

         1010 : case catstatus of
               0:begin
                 if op_mode=op_sat then
                  begin
                   catstatus:=5100;
                   catreturn1:=1010;
                   catreturn2:=5101;
                  end else catstatus:=1010;     // simplex: only one VFO
                 hamlib_timeout:=GetTickCount64 + 500;
               end;
          end;




         1030 : case catstatus of
               0 : begin

                    case op_mode of
                          op_sat : begin
                                    catstatus:=5100; // set sub
                                    catreturn1:=1030;
                                    catreturn2:=5101;
                                   end;
                          op_split : begin
                                    catstatus:=1030; // set sub
                                   end;
                          op_normal : catstatus:=1030;
                     end;

                    hamlib_timeout:=GetTickCount64 + 1000;
               end;
         end;


         1100 : case catstatus of
               0:begin
                 catstatus:=1100;
                 hamlib_timeout:=GetTickCount64 + 500;
               end;
          end;



         5000:begin
                hamlib_answer('VFOA VFOB'+lf+'RPRT 0'+lf);
                catstatus:=0;
                completed:=true;
              end;

         5010:begin

                zz:='get_vfo_info: currVFO VFOA'+lf;
                zz:=zz+'Freq: '+inttostr(main_frequency)+lf;
                zz:=zz+'Mode: '+mode_to_str(main_mode)+lf;
                zz:=zz+'Width: 2400'+lf;
                zz:=zz+'Split: ';
                if op_mode=op_sat then zz:=zz+'1'+lf
                                  else zz:=zz+'0'+lf;
                if op_mode=op_sat then zz:=zz+'Satmode: 1'+crlf
                                  else zz:=zz+'Satmode: 0'+crlf;
                zz:=zz+'RPRT 0'+crlf;
                hamlib_answer(zz);
                catstatus:=0;
                completed:=true;

              end;

         5020:begin
                zz:='get_vfo_info: currVFO VFOB'+lf;
                zz:=zz+'Freq: '+inttostr(sub_frequency)+lf;
                zz:=zz+'Mode: '+mode_to_str(sub_mode)+lf;
                zz:=zz+'Width: 2400'+lf;
                zz:=zz+'Split: ';
                if op_mode=op_sat then zz:=zz+'1'+lf
                                  else zz:=zz+'0'+lf;
                if op_mode=op_sat then zz:=zz+'Satmode: 1'+crlf
                                  else zz:=zz+'Satmode: 0'+crlf;
                zz:=zz+'RPRT 0'+crlf;
                hamlib_answer(zz);
                catstatus:=0;
                completed:=true;

              end;

          5030:begin
                 zz:='VFO=VFOA Freq='+inttostr(main_frequency)+
                     ' Mode='+mode_to_str(main_mode)+' Width=3000 RX=1 TX=0'+ lf +
                     'VFO=VFOB Freq='+inttostr(sub_frequency)+' Mode='+mode_to_str(sub_mode)+
                     ' Width=3000 RX=0 TX=1' +lf +
                     'Split=0 SatMode=';
                 if op_mode=op_sat then zz:=zz+'1' else zz:=zz+'0';
                 zz:=zz+lf+
                     'Rig=IC-9700'+lf+
                     'App=Hamlib'+lf+
                     'Version=20241103 1.1.0'+lf+
                     'Model=3081'+lf+
                     'CRC=0x4f1aa1cc'+lf;
                 hamlib_answer(zz);
                 catstatus:=0;
                 completed:=true;

               end;
          5040 : case catstatus of      // read main mode
                         0 : begin
                           catstatus:=5040;
                           hamlib_timeout:=GetTickCount64 + 500;
                         end;
                         5044 : begin
                           main_mode:=parameter;
                           hamlib_answer(mode_to_str(main_mode));

                           catstatus:=0;
                           completed:=true;
                         end;
                    end;

          5050 : case catstatus of
                      0 : begin
                           catstatus:=5050;
                           hamlib_timeout:=GetTickCount64 + 500;
                      end;
                   5052 : begin
                        aggvalue(catstatus,parameter);
                        catstatus:=5053;
                   end;
                   5055 : begin
                          aggvalue(catstatus,parameter);
                          catstatus:=5056;
                   end;
                   5058 : begin

                     aggvalue(catstatus,parameter);
                        catstatus:=0;
                        completed:=true;
                   end;

          end;

          9990:begin                  // command not accepted: parameter = error code
                hamlib_answer('RPRT '+inttostr(parameter));
                completed:=true;
               end;

         end;
       end;
    if completed then hamlib_done;
   end;
end;


function ls1WriteBuffer(var buf;len:integer):boolean;
var sts : longint;
begin
 sts:=SerWrite(serial_handler,buf,len);
 ls1WriteBuffer:=sts=len;
end;


function ls1Active:boolean;
begin
 ls1Active:=ls1_status;
end;


const ERROR_NO_SUCH_DEVICE = 433;
      ERROR_DEVICE_NOT_CONNECTED = 1167;

var read_errors : integer = 0;      // serial thread only

procedure ls1RxData(Sender: TObject);

var len:integer;
    err:dword;
begin
 // SerRead returns at once: a read that waits would also delay every write
 SetLastError(0);
 len:=SerRead(serial_handler,rx_buffer[rx_wr_ptr],com_buffer_size-rx_wr_ptr);
 err:=GetLastError;
 if len<=0 then sleep(1);
 if len>0 then
  begin
   rx_wr_ptr:=(rx_wr_ptr+len) mod com_buffer_size;
   read_errors:=0;
   work_event.SetEvent;
  end else
  case err of           // USB cable unplugged or radio switched off
   ERROR_ACCESS_DENIED,ERROR_INVALID_HANDLE,ERROR_BAD_COMMAND,ERROR_GEN_FAILURE,
   ERROR_FILE_NOT_FOUND,ERROR_NO_SUCH_DEVICE,ERROR_DEVICE_NOT_CONNECTED,ERROR_OPERATION_ABORTED:
     begin
      inc(read_errors);
      if read_errors>=5 then
       begin
        read_errors:=0;
        ls1_status:=false;
        com_lost:=true;             // Timer1 closes the port
       end else sleep(10);
     end;
   else read_errors:=0;
  end;
end;

procedure TForm1.tcp1Accept(aSocket: TLSocket);
begin
  rx_lines.AddObject('',aSocket);
  writelog('Accepted connection');
end;

procedure TForm1.tcp1Disconnect(aSocket: TLSocket);
var k:integer;
begin
  queue_cs.Enter;
  try
   for k:=0 to sock_buffer_size-1 do
     if sock_buffer[k].aSock=aSocket then sock_buffer[k].aSock:=nil;
   for k:=replies.Count-1 downto 0 do
     if replies.Objects[k]=aSocket then replies.Delete(k);
  finally
   queue_cs.Leave;
  end;
  k:=rx_lines.IndexOfObject(aSocket);
  if k>=0 then rx_lines.Delete(k);

  // the client that started the transmission is gone: back to receive
  if ptt_by_cat and (ptt_sock=aSocket) then hamlib_add_opcode(110,nil,0);
  writelog('Client disconnected');
end;

procedure tform1.hamlib_add_opcode(opc:integer;s:TLSocket; parm:integer);
begin
 cmd_taken:=true;
 if (sock_buffer_wr_ptr+1) mod sock_buffer_size=sock_buffer_rd_ptr then
  begin                             // queue full
   if s<>nil then s.SendMessage('RPRT -7'+lf);
   exit;
  end;
 with sock_buffer[sock_buffer_wr_ptr] do
  begin
    aSock:=s;
    opcode:=opc;
    parameter:=parm;
  end;
 if opc=5050 then meter_pending:=true;
 sock_buffer_wr_ptr:=(sock_buffer_wr_ptr+1) mod sock_buffer_size;
 work_event.SetEvent;
end;

procedure TForm1.tcp1Receive(aSocket: TLSocket);
var z:string;
    k,p:integer;
begin

 if aSocket.GetMessage(z)<=0 then exit;

 k:=rx_lines.IndexOfObject(aSocket);
 if k<0 then k:=rx_lines.AddObject('',aSocket);
 z:=rx_lines[k]+z;

 p:=pos(lf,z);
 while p>0 do
  begin
   process_line(aSocket,copy(z,1,p-1));
   delete(z,1,p);
   p:=pos(lf,z);
  end;

 if length(z)>1024 then z:='';          // not a command line
 k:=rx_lines.IndexOfObject(aSocket);
 if k>=0 then rx_lines[k]:=z;
end;

// every command line gets exactly one reply
procedure TForm1.process_line(aSocket:TLSocket; z:string);
var w:string;
    md:integer;
    n:int64;

  // w:= first parameter after the command (l = length of the command)
  procedure get_param(l:integer);
  begin
   w:=trim(copy(z,l+1,length(z)));
   if pos(' ',w)>0 then w:=copy(w,1,pos(' ',w)-1);
  end;

  // number in w, between lo and hi
  function get_number(lo,hi:int64):boolean;
  begin
   if pos('.',w)>0 then w:=copy(w,1,pos('.',w)-1);   // 145900000.000
   get_number:=TryStrToInt64(w,n) and (n>=lo) and (n<=hi);
  end;

  procedure add_frequency(opc:integer);
  begin
   get_param(1);
   if get_number(0,maxint) and valid_frequency(n) then hamlib_add_opcode(opc,aSocket,n)
                                                  else hamlib_add_opcode(9990,aSocket,-1);
  end;

  procedure add_mode(opc:integer);
  begin
   get_param(1);
   md:=str_to_mode(w);
   if md>=0 then hamlib_add_opcode(opc,aSocket,md)
            else hamlib_add_opcode(9990,aSocket,-1);
  end;

  procedure add_number(opc,l:integer;lo,hi:int64);
  begin
   get_param(l);
   if get_number(lo,hi) then hamlib_add_opcode(opc,aSocket,n)
                        else hamlib_add_opcode(9990,aSocket,-1);
  end;

begin

 while (length(z)>0) and (ord(z[length(z)])<$20) do delete(z,length(z),1);    // pulisco eventuali CR o LF

 while copy(z,1,1)=' ' do delete(z,1,1);
 while copy(z,1,1)=';' do delete(z,1,1);
 while copy(z,1,1)='+' do delete(z,1,1);
 while copy(z,length(z),1)=' ' do delete(z,length(z),1);

 writelog('Received <'+z+'>');
 if length(z)=0 then exit;

 cmd_taken:=false;
 case z[1] of
      'a':hamlib_add_opcode(10,aSocket,0);

      'U':begin
        w:=uppercase(trim(copy(z,2,length(z))));
        if w='DUPLEX' then hamlib_add_opcode(20,aSocket,0);
        if w='SIMPLEX' then hamlib_add_opcode(30,aSocket,0);
        if w='SPLIT' then hamlib_add_opcode(120,aSocket,0);
        if copy(w,1,5)='TONE ' then
         begin
          z:=w;
          add_number(1030,5,0,1);
         end;
      end;
      'f':hamlib_add_opcode(40,aSocket,0);    //
      'F':add_frequency(50);

      'C':begin  // CTCSS, tenths of Hz
           case op_mode of
                op_sat,op_normal : add_number(1010,1,1,2999);
                else               hamlib_add_opcode(9990,aSocket,-11);
           end;
          end;

      'i':if op_mode=op_normal then hamlib_add_opcode(40,aSocket,0)   // simplex: only one VFO
                               else hamlib_add_opcode(160,aSocket,0);
      'I':begin
           case op_mode of
                op_sat : if ptt_on then add_frequency(1000)
                                   else add_frequency(70);
                op_split : add_frequency(130);

                // simplex: while transmitting, the active VFO is the TX frequency
                op_normal : if ptt_on then add_frequency(50)
                                      else hamlib_add_opcode(9990,aSocket,-11);
            end;
          end;

      'M':add_mode(80);

      'm':hamlib_add_opcode(5040,aSocket,0);

      'X':if op_mode=op_normal then
           begin
            if ptt_on then add_mode(80)
                      else hamlib_add_opcode(9990,aSocket,-11);
           end else add_mode(90);

      't':hamlib_add_opcode(100,aSocket,0);

      'T':add_number(110,1,0,3);

      'V':if z='V ?' then hamlib_add_opcode(5000,aSocket,0);

      '\':begin
           if z='\get_vfo_info VFOA' then hamlib_add_opcode(5010,aSocket,0);
           if z='\get_vfo_info VFOB' then hamlib_add_opcode(5020,aSocket,0);
           if z='\get_rig_info' then hamlib_add_opcode(5030,aSocket,0);
           if z='\get_mode' then hamlib_add_opcode(5040,aSocket,0);
           if z='\get_freq' then hamlib_add_opcode(40,aSocket,0);
           if copy(z,1,8)='\set_ptt' then add_number(110,8,0,3);
      end;

 end;

 if not cmd_taken then hamlib_add_opcode(9990,aSocket,-11);   // unknown command

end;

procedure TForm1.Timer1Timer(Sender: TObject);
begin
  if com_lost then
   begin
    com_lost:=false;
    SerClose(serial_handler);
    ptt_on:=false;
    ptt_by_cat:=false;
    sub_selected:=false;
    bt_connect.Caption:='Connect';
    cb_port.Enabled:=true;
    e_resp.Text:='COM port lost';
   end;

  if op_mode<>dsp_op_mode then
   begin
    dsp_op_mode:=op_mode;
    e_opmode.Text:=d_op_mode[dsp_op_mode];
   end;



  if ls1Active and ptt_on and cb_txprm.Checked then
   begin
    if not meter_pending then hamlib_add_opcode(5050,nil,0)
   end else
      begin
       meter_pwr.Position:=0;
       meter_swr.Position:=0;
       meter_alc.Position:=0;
      end;
end;

procedure civ_prepare(var b:t_civ_msg);
begin
 b.head1:=$FE;      //1
 b.head2:=$FE;      //2
 b.addr_dst:=civ_addr;   //3
 b.addr_src:=$E0;   //4
end;

function civ_response_ok(b:t_civ_msg):boolean;
begin
 with b do if
  (head1 = $fe) and
  (head2 = $fe) and
  (addr_dst = $e0) and
  (addr_src = civ_addr) and
  (cmd_code = $fb) and
  (cmd_subcode = $fd) then civ_response_ok:=true
                      else civ_response_ok:=false;
end;

function civ_response_failure(b:t_civ_msg):boolean;
begin
 with b do if
  (head1 = $fe) and
  (head2 = $fe) and
  (addr_dst = $e0) and
  (addr_src = civ_addr) and
  (cmd_code = $fa) and
  (cmd_subcode = $fd) then civ_response_failure:=true
                      else civ_response_failure:=false;
end;


function change_band(f1,f2:integer):boolean;
begin
 change_band:=band_of(f1)<>band_of(f2);
end;

// true if the frame is the answer to the command in progress. Anything else (echo of our
// own commands, CI-V transceive, late replies) is ignored. len = length including FD
function civ_expected(var b:t_civ_msg;len:integer):boolean;

  function is_reply(cmd,sub,minlen:integer):boolean;
  begin
   is_reply:=(b.cmd_code=cmd) and ((sub<0) or (b.cmd_subcode=sub)) and (len>=minlen);
  end;

begin
 civ_expected:=false;
 if (b.addr_dst<>$E0) or (b.addr_src<>civ_addr) then exit;
 if civ_response_failure(b) then exit(true);
 case catstatus of
      41           : civ_expected:=is_reply($03,-1,11);
      71,101,1021  : civ_expected:=is_reply($1C,$00,8);
      1101,5201    : civ_expected:=is_reply($16,$5A,8);
      1103         : civ_expected:=is_reply($0F,-1,7);
      5041         : civ_expected:=is_reply($04,-1,8);
      5043         : civ_expected:=is_reply($1A,$06,8);
      5051         : civ_expected:=is_reply($15,$11,9);
      5054         : civ_expected:=is_reply($15,$12,9);
      5057         : civ_expected:=is_reply($15,$13,9);
      else           civ_expected:=civ_response_ok(b);
 end;
end;

// direct writes to the radio, only while the CAT thread is stopped or paused
procedure TForm1.release_radio;

  procedure put(const a:array of byte);
  var b:array[0..15] of byte;
      k:integer;
  begin
   b[0]:=$FE;b[1]:=$FE;b[2]:=civ_addr;b[3]:=$E0;
   for k:=0 to high(a) do b[4+k]:=a[k];
   b[5+high(a)]:=$FD;
   SerWrite(serial_handler,b,6+high(a));
   sleep(40);                       // time for the radio to answer
  end;

begin
 if not (ptt_by_cat or sub_selected) then exit;
 sleep(40);                         // a command may still be in progress
 if ptt_by_cat then put([$1C,$00,$00]);     // receive
 if sub_selected then put([$07,$D0]);       // select MAIN
 ptt_by_cat:=false;
 ptt_on:=false;
 sub_selected:=false;
end;

procedure cat_process;
var z:string;
    bb:byte;
    eq:boolean;
    k,fr:integer;
    locbuf : t_bufarray absolute rx_civ_msg;
begin

    point:=200;

   if ls1Active then
    begin
     point:=202;

     civ_prepare(civ_buf);



     case catstatus of
// ======== SET SATELLITE MODE ======================================
        20:begin
            civ_buf.cmd_code:=$16;
            civ_buf.cmd_subcode:=$5A;
            civ_buf.payload[0]:=$01;
            civ_buf.payload[1]:=$FD;
            if ls1WriteBuffer(civ_buf,8) then  catstatus:=21;
        end;
        22:begin
            if (main_frequency>400000000) and (main_frequency<500000000) then
             begin
              pend_main:=main_frequency;
              pend_sub:=145900000;
              civ_prepare_1a07(chn_num,pend_main,pend_sub)
             end else
             begin
               pend_main:=main_frequency;
               pend_sub:=435900000;
               civ_prepare_1a07(chn_num,pend_main,pend_sub);
             end;
            if ls1WriteBuffer(civ_1a07,sizeof(civ_1a07)) then
            catstatus:=23;
           end;
        24:begin
          civ_buf.cmd_code:=$08;     //5
          civ_buf.cmd_subcode:=$00;  //6
          int_to_bcd(@civ_buf.payload[0],chn_num,1);  // 7
          civ_buf.payload[1]:=$FD;   //8
          if ls1WriteBuffer(civ_buf,8) then
          catstatus:=25;
        end;
        26:begin
          civ_buf.cmd_code:=$07;     //5  select MAIN section
          civ_buf.cmd_subcode:=$D0;  //6
          civ_buf.payload[0]:=$FD;   //7
          if ls1WriteBuffer(civ_buf,7) then
          catstatus:=27;
        end;

// ============ SET NORMAL MODE ================================================
        30:begin                             // set normal mode
            civ_buf.cmd_code:=$16;
            civ_buf.cmd_subcode:=$5A;
            civ_buf.payload[0]:=$00;
            civ_buf.payload[1]:=$FD;
            if ls1WriteBuffer(civ_buf,8) then
            catstatus:=31;
        end;
        32:begin
            civ_buf.cmd_code:=$0f;
            civ_buf.cmd_subcode:=$00;
            civ_buf.payload[0]:=$FD;          // no split
            if ls1WriteBuffer(civ_buf,7) then  catstatus:=33;
        end;

// ========== READ MAIN FREQUENCY ==============================================
        40:begin                             // read main frequency
            civ_buf.cmd_code:=$03;
            civ_buf.cmd_subcode:=$fd;
            if ls1WriteBuffer(civ_buf,6) then
            catstatus:=41;
        end;

// ============= WRITE MAIN FREQUENCY ==========================================
        50:begin
            fr:=sock_buffer[sock_buffer_rd_ptr].parameter;
            case op_mode of
               op_sat: // write main frequency in sat mode
                begin
                 if change_band(fr,main_frequency) then
                  begin
                   pend_main:=fr;
                   if change_band(fr,sub_frequency) then pend_sub:=sub_frequency
                                                    else pend_sub:=main_frequency;
                   sat_next:=55;
                   catstatus:=5200;
                  end else
                  begin
                   civ_buf.cmd_code:=$05;           // 5
                   int_to_bcd(p_freq_bcd(@civ_buf.cmd_subcode),fr,5);
                   civ_buf.payload[4]:=$FD;
                   if ls1WriteBuffer(civ_buf,11) then
                   catstatus:=59
                  end;
                end;
               op_normal: begin
                 civ_buf.cmd_code:=$05;           // 5
                 int_to_bcd(p_freq_bcd(@civ_buf.cmd_subcode),fr,5);
                 civ_buf.payload[4]:=$FD;
                 if ls1WriteBuffer(civ_buf,11) then
                 catstatus:=59
               end;
               op_split: begin
                 civ_buf.cmd_code:=$25;           // 5
                 civ_buf.cmd_subcode:=00;         // 6  <- selected VFO
                 int_to_bcd(p_freq_bcd(@civ_buf.payload[0]),fr,5);
                 civ_buf.payload[5]:=$FD;
                 if ls1WriteBuffer(civ_buf,12) then catstatus:=60
               end;
            end;
        end;
        52:begin
          civ_buf.cmd_code:=$08;     //5
          civ_buf.cmd_subcode:=$00;  //6
          int_to_bcd(@civ_buf.payload[0],chn_num,1);  // 7
          civ_buf.payload[1]:=$FD;   //8
          if ls1WriteBuffer(civ_buf,8) then catstatus:=53;
        end;
        55:begin
          civ_prepare_1a07(chn_num,pend_main,pend_sub);
          if ls1WriteBuffer(civ_1a07,sizeof(civ_1a07)) then catstatus:=51;
        end;
        61:begin
            civ_buf.cmd_code:=$0f;
            civ_buf.cmd_subcode:=$00;
            if op_mode=op_split then civ_buf.cmd_subcode:=$01;
            civ_buf.payload[0]:=$FD;          // split
            if ls1WriteBuffer(civ_buf,7) then  catstatus:=62;
        end;

// =============== WRITE SUB FREQUENCY USING CHANNEL 99 ========================
        70:begin
            civ_buf.cmd_code:=$1c;    // qui devo prima chiedere alla radio se è in TX...
            civ_buf.cmd_subcode:=00;
            civ_buf.payload[0]:=$FD;   //7
            if ls1WriteBuffer(civ_buf,7) then catstatus:=71;
        end;
        72:begin
          fr:=sock_buffer[sock_buffer_rd_ptr].parameter;
          pend_sub:=fr;
          if change_band(fr,main_frequency) then pend_main:=main_frequency
                                            else pend_main:=sub_frequency;  // bands exchanged

          civ_prepare_1a07(chn_num,pend_main,pend_sub);

          if ls1WriteBuffer(civ_1a07,sizeof(civ_1a07)) then catstatus:=73;
        end;
        74:begin

          civ_buf.cmd_code:=$08;     //5
          civ_buf.cmd_subcode:=$00;  //6
          int_to_bcd(@civ_buf.payload[0],chn_num,1);  // 7
          civ_buf.payload[1]:=$FD;   //8
          if ls1WriteBuffer(civ_buf,8) then catstatus:=75;
        end;

// ============= SET MAIN MODE =================================================
        80:begin
          civ_buf.cmd_code:=$06;     //5
          int_to_bcd(p_freq_bcd(@civ_buf.cmd_subcode),sock_buffer[sock_buffer_rd_ptr].parameter mod 100,1); // 6
          civ_buf.payload[0]:=$01;
          civ_buf.payload[1]:=$FD;
          if ls1WriteBuffer(civ_buf,8) then catstatus:=81;
        end;
        82:begin
          civ_buf.cmd_code:=$1A;     //5
          civ_buf.cmd_subcode:=$06;
          civ_buf.payload[1]:=$01;
          if sock_buffer[sock_buffer_rd_ptr].parameter>99 then civ_buf.payload[0]:=$01
                                                          else
                                                            begin
                                                             civ_buf.payload[0]:=$00;
                                                             civ_buf.payload[1]:=$00;
                                                            end;
          civ_buf.payload[2]:=$FD;
          if ls1WriteBuffer(civ_buf,9) then
          catstatus:=83;
        end;

// ============== SET SUB MODE =================================================
        90:begin        // sub mode
            case op_mode of
               op_sat: begin
                        sat_next:=95;
                        catstatus:=5200;
                       end;

               op_split : begin
                           civ_buf.cmd_code:=$26;           // 5
                           civ_buf.cmd_subcode:=01;         // 6  <- unselected VFO
                           int_to_bcd(p_freq_bcd(@civ_buf.payload[0]),
                            sock_buffer[sock_buffer_rd_ptr].parameter mod 100,1);
                           if sock_buffer[sock_buffer_rd_ptr].parameter>99 then civ_buf.payload[1]:=$01
                                                                           else civ_buf.payload[1]:=$00;
                           civ_buf.payload[2]:=$01;
                           civ_buf.payload[3]:=$fd;
                           if ls1WriteBuffer(civ_buf,10) then catstatus:=93;
               end;
               op_normal : catstatus:=9999; // error
            end;
        end;
        95:begin
          civ_prepare_1a07(chn_num,main_frequency,sub_frequency);
          k:=sock_buffer[sock_buffer_rd_ptr].parameter;
          int_to_bcd(p_freq_bcd(@civ_1a07.tx.mode[0]), k mod 100,1);
          if k>99 then civ_1a07.tx.datamode:=1
                  else civ_1a07.tx.datamode:=0;
          if tone_enabled and ((k mod 100)=5) then civ_1a07.tx.tone:=$01
                                              else civ_1a07.tx.tone:=$00;

          if ls1WriteBuffer(civ_1a07,sizeof(civ_1a07)) then    catstatus:=91;
        end;
        92:begin
          civ_buf.cmd_code:=$08;     //5
          civ_buf.cmd_subcode:=$00;  //6
          int_to_bcd(@civ_buf.payload[0],chn_num,1); // 7
          civ_buf.payload[1]:=$FD;   //8
          if ls1WriteBuffer(civ_buf,8) then
          catstatus:=93;
        end;

// =============== READ PTT STATUS =============================================
       100:begin
          civ_buf.cmd_code:=$1C;     //5
          civ_buf.cmd_subcode:=$00;  //6
          civ_buf.payload[0]:=$FD;   //7
          if ls1WriteBuffer(civ_buf,7) then
          catstatus:=101;
        end;

// =============== WRITE PTT STATUS ============================================
       110:begin
          civ_buf.cmd_code:=$1C;     //5
          civ_buf.cmd_subcode:=$00;  //6
          k:=$00;
          if sock_buffer[sock_buffer_rd_ptr].parameter>0 then k:=$01;
          civ_buf.payload[0]:=k;
          civ_buf.payload[1]:=$FD;
          if ls1WriteBuffer(civ_buf,8) then
          catstatus:=111;
        end;

// =============== SET SPLIT MODE ==============================================
       120:begin                             // set split mode
           civ_buf.cmd_code:=$16;
           civ_buf.cmd_subcode:=$5A;
           civ_buf.payload[0]:=$00;          // satellite off
           civ_buf.payload[1]:=$FD;
           if ls1WriteBuffer(civ_buf,8) then  catstatus:=121;
       end;
       122:begin                             // set split mode
           civ_buf.cmd_code:=$16;
           civ_buf.cmd_subcode:=$59;
           civ_buf.payload[0]:=$00;          // dual watch off
           civ_buf.payload[1]:=$FD;

           if ls1WriteBuffer(civ_buf,8) then  catstatus:=123;
       end;
       124:begin                             // set split mode
           civ_buf.cmd_code:=$0f;
           civ_buf.cmd_subcode:=$01;
           civ_buf.payload[0]:=$FD;          // split mode

           if ls1WriteBuffer(civ_buf,7) then  catstatus:=125;
       end;

// =============== WRITE SUB FREQUENCY WHEN IN SPLIT MODE ======================
       130: begin
             civ_buf.cmd_code:=$25;           // 5
             civ_buf.cmd_subcode:=01;         // 6  <- unselected VFO
             int_to_bcd(p_freq_bcd(@civ_buf.payload[0]),sock_buffer[sock_buffer_rd_ptr].parameter,5);
             civ_buf.payload[5]:=$FD;
             if ls1WriteBuffer(civ_buf,12) then catstatus:=131
            end;

// ============ WRITE SUB FREQUENCY IN SAT MODE AND TX =========================
       1000:begin
            civ_buf.cmd_code:=$07;     //5  select SUB section
            civ_buf.cmd_subcode:=$D1;  //6
            civ_buf.payload[0]:=$FD;   //7
            sub_selected:=true;
            if ls1WriteBuffer(civ_buf,7) then     catstatus:=1001;
       end;
       1002:begin
         civ_buf.cmd_code:=$05;           // 5
         int_to_bcd(p_freq_bcd(@civ_buf.cmd_subcode),
          sock_buffer[sock_buffer_rd_ptr].parameter,5);
         civ_buf.payload[4]:=$FD;
         if ls1WriteBuffer(civ_buf,11) then catstatus:=1003;
       end;
       1004:begin
             civ_buf.cmd_code:=$07;     //5  select MAIN section
             civ_buf.cmd_subcode:=$D0;  //6
             civ_buf.payload[0]:=$FD;   //7
             if ls1WriteBuffer(civ_buf,7) then catstatus:=1005;
       end;
// ============ WRITE REP TONE IN SAT MODE  =========================
        1010:begin
          civ_buf.cmd_code:=$1B;           // 5
          civ_buf.cmd_subcode:=$00;        // 6
          int_to_bcd_tone(p_freq_bcd(@civ_buf.payload[0]),      // 7 8 9
           sock_buffer[sock_buffer_rd_ptr].parameter,3);
          civ_buf.payload[3]:=$FD;
          if ls1WriteBuffer(civ_buf,10) then catstatus:=1011;
        end;



// =============== WRITE SUB TONE USING CHANNEL 99 ========================
        1020:begin
            civ_buf.cmd_code:=$1c;    // qui devo prima chiedere alla radio se è in TX...
            civ_buf.cmd_subcode:=00;
            civ_buf.payload[0]:=$FD;   //7
            if ls1WriteBuffer(civ_buf,7) then catstatus:=1021;
        end;
        1022:begin

          civ_prepare_1a07(chn_num,main_frequency,sub_frequency);

          int_to_bcd(p_freq_bcd(@civ_1a07.rx.freq), main_frequency,5);
          int_to_bcd(p_freq_bcd(@civ_1a07.rx.mode[0]), main_mode mod 100,1);
          civ_1a07.rx.mode[1]:=$01;
          if main_mode>99 then civ_1a07.rx.datamode:=1
                          else civ_1a07.rx.datamode:=0;

          int_to_bcd(p_freq_bcd(@civ_1a07.tx.freq), sub_frequency,5);
          int_to_bcd(p_freq_bcd(@civ_1a07.tx.mode[0]), sub_mode mod 100,1);
          civ_1a07.tx.mode[1]:=$01;
          if sub_mode>99  then civ_1a07.tx.datamode:=1
                          else civ_1a07.tx.datamode:=0;

          int_to_bcd_tone(p_freq_bcd(@civ_1a07.tx.reptonefreq[0]),
             sock_buffer[sock_buffer_rd_ptr].parameter,3);

          if ls1WriteBuffer(civ_1a07,sizeof(civ_1a07)) then catstatus:=1023;
        end;
        1024:begin

          civ_buf.cmd_code:=$08;     //5
          civ_buf.cmd_subcode:=$00;  //6
          int_to_bcd(@civ_buf.payload[0],chn_num,1);  // 7
          civ_buf.payload[1]:=$FD;   //8
          if ls1WriteBuffer(civ_buf,8) then catstatus:=1025;
        end;

// ============ ENABLE/DISABLE SUB TONE =========================
      1030:begin
        civ_buf.cmd_code:=$16;           // 5
        civ_buf.cmd_subcode:=$42;        // 6
        civ_buf.payload[0]:=sock_buffer[sock_buffer_rd_ptr].parameter and $01;
        civ_buf.payload[1]:=$FD;
        if ls1WriteBuffer(civ_buf,8) then catstatus:=1031;
      end;


// ============ READ SATELLITE AND SPLIT MODE =================================
      // chiedo alla radio se è in SAT mode...
      1100:begin
            civ_buf.cmd_code:=$16;     //5
            civ_buf.cmd_subcode:=$5a;  //6
            civ_buf.payload[0]:=$FD;   //7
            if ls1WriteBuffer(civ_buf,7) then catstatus:=1101;
      end;
      1102:begin
            civ_buf.cmd_code:=$0f;     //5
            civ_buf.cmd_subcode:=$FD;  //6
            if ls1WriteBuffer(civ_buf,6) then catstatus:=1103;
      end;



// ============ GET MAIN MODE ==================================================
      5040:begin    // get_mode
        civ_buf.cmd_code:=$04;     //5
        civ_buf.cmd_subcode:=$FD;  //6
        if ls1WriteBuffer(civ_buf,6) then catstatus:=5041;
      end;
      5042:begin    // digital ?
        civ_buf.cmd_code:=$1a;     //5
        civ_buf.cmd_subcode:=$06;  //6
        civ_buf.payload[0]:=$FD;  //7
        if ls1WriteBuffer(civ_buf,7) then catstatus:=5043;
      end;

// ============ GET  TX PWR SWR ALC ============================================
      5050:begin    // get_pwr
        civ_buf.cmd_code:=$15;     //5
        civ_buf.cmd_subcode:=$11;  //6
        civ_buf.payload[0]:=$FD;
        if ls1WriteBuffer(civ_buf,7) then catstatus:=5051;
      end;
      5053:begin    // get_swr
        civ_buf.cmd_code:=$15;     //5
        civ_buf.cmd_subcode:=$12;  //6
        civ_buf.payload[0]:=$FD;
        if ls1WriteBuffer(civ_buf,7) then catstatus:=5054;
      end;
      5056:begin    // get_alc
        civ_buf.cmd_code:=$15;     //5
        civ_buf.cmd_subcode:=$13;  //6
        civ_buf.payload[0]:=$FD;
        if ls1WriteBuffer(civ_buf,7) then catstatus:=5057;
      end;

// ==========  SELECT SUB SECTION IN SAT ==========================================
      5100:begin
        civ_buf.cmd_code:=$07;     //5  select SUB section
        civ_buf.cmd_subcode:=$D1;  //6
        civ_buf.payload[0]:=$FD;   //7
        sub_selected:=true;
        if ls1WriteBuffer(civ_buf,7) then     catstatus:=5199;
      end;

// ==========  SELECT MAIN SECTION IN SAT ==========================================
      5101,5110:begin              // 5110: after an error, outside any command
        civ_buf.cmd_code:=$07;     //5  select MAIN section
        civ_buf.cmd_subcode:=$D0;  //6
        civ_buf.payload[0]:=$FD;   //7
        if ls1WriteBuffer(civ_buf,7) then
         if catstatus=5101 then catstatus:=5198
                           else catstatus:=5111;
      end;

// ==========  IS THE RADIO STILL IN SATELLITE MODE? ==========================
      // outside satellite mode, command 08 would recall an ordinary memory
      5200:begin
        civ_buf.cmd_code:=$16;     //5
        civ_buf.cmd_subcode:=$5A;  //6
        civ_buf.payload[0]:=$FD;   //7
        if ls1WriteBuffer(civ_buf,7) then     catstatus:=5201;
      end;


     end;
     point:=203;
    end;
   point:=204;
   if rx_wr_ptr<>rx_rd_ptr then
    begin
      z:='';
      while rx_rd_ptr<>rx_wr_ptr do
       begin
         bb:=rx_buffer[rx_rd_ptr];
         rx_rd_ptr:=(rx_rd_ptr+1) mod 1024;

         case rx_civ_sts of
              0:if bb=$FE then
                 begin
                  locbuf[0]:=bb;
                  rx_civ_ptr:=1;
                  rx_civ_sts:=1;
                end;
              1:if bb=$FE then
                 begin
                  locbuf[1]:=bb;
                  rx_civ_ptr:=2;
                  rx_civ_sts:=2;
                end else rx_civ_sts:=0;
              2:if bb=$FE then           // never inside a frame: a new one begins
                 begin
                  locbuf[1]:=bb;
                  rx_civ_ptr:=2;
                 end else
                 begin
                 if rx_civ_ptr<1024 then
                   begin
                     locbuf[rx_civ_ptr]:=bb;
                     inc(rx_civ_ptr)
                   end;
                 if bb=$FD then
                    begin
                     rx_civ_sts:=0;

                     if civ_expected(rx_civ_msg,rx_civ_ptr) then
                     case catstatus of

                      21   : if civ_response_ok(rx_civ_msg) then catstatus:=22   // ok
                                                            else catstatus:=9999;
                      23   : if civ_response_ok(rx_civ_msg) then catstatus:=24   // ok
                                                            else catstatus:=9999;
                      25   : if civ_response_ok(rx_civ_msg) then
                              begin
                               catstatus:=26;   // ok
                               main_frequency:=pend_main;
                               sub_frequency:=pend_sub;
                               sub_known:=true;
                              end else catstatus:=9999;

                      27   : if civ_response_ok(rx_civ_msg) then
                              begin
                               catstatus:=9998;   // ok
                               op_mode:=op_sat;
                               sub_selected:=false;
                              end             else    catstatus:=9999;

                      31   : if civ_response_ok(rx_civ_msg) then catstatus:=32   // ok
                                            else    catstatus:=9999;

                      33   : if civ_response_ok(rx_civ_msg) then
                                          begin
                                           catstatus:=9998;   // ok
                                           op_mode:=op_normal;

                                          end             else    catstatus:=9999;


                      41   : if civ_response_failure(rx_civ_msg) then catstatus:=9999
                                                                 else
                              begin

                               if rx_civ_msg.cmd_code=03 then
                                begin
                                 main_frequency:=bcd_to_int(p_freq_bcd(@rx_civ_msg.cmd_subcode),5);
                                 sock_buffer[sock_buffer_rd_ptr].parameter:=main_frequency;
                                 catstatus:=42;
                                end else catstatus:=9999;
                              end;

                      51   : if civ_response_ok(rx_civ_msg) then catstatus:=52   // ok
                                                            else catstatus:=9999;

                      53   : if civ_response_ok(rx_civ_msg) then
                              begin
                               catstatus:=9998;   // ok
                               main_frequency:=pend_main;
                               sub_frequency:=pend_sub;
                               sub_known:=true;
                              end else catstatus:=9999;

                      59 : if civ_response_ok(rx_civ_msg) then
                            begin
                             if change_band(main_frequency,sock_buffer[sock_buffer_rd_ptr].parameter)
                              then catstatus:=61 else
                              begin
                               catstatus:=9998;
                               main_frequency:=sock_buffer[sock_buffer_rd_ptr].parameter;
                              end
                            end else  catstatus:=9999;  // errore


                      60 : if civ_response_ok(rx_civ_msg) then
                            begin
                             if change_band(main_frequency,sock_buffer[sock_buffer_rd_ptr].parameter)
                              then catstatus:=61 else
                              begin
                               catstatus:=9998;
                               main_frequency:=sock_buffer[sock_buffer_rd_ptr].parameter;
                              end
                            end                              else  catstatus:=9999;  // errore

                      62 : if civ_response_ok(rx_civ_msg) then
                              begin
                                  catstatus:=9998;
                                  main_frequency:=sock_buffer[sock_buffer_rd_ptr].parameter;
                              end else  catstatus:=9999;  // errore


                      71 : if civ_response_failure(rx_civ_msg) then catstatus:=9999  // errore
                              else begin
                               ptt_on:=rx_civ_msg.payload[0]>0;
                               if ptt_on then catstatus:=1000 // se in tx allora switch a sub
                                         else
                                if sub_known and
                                   (sock_buffer[sock_buffer_rd_ptr].parameter=sub_frequency)
                                  then catstatus:=9998        // unchanged: no memory write
                                  else
                                   begin
                                    sat_next:=72;
                                    catstatus:=5200;
                                   end;

                              end;


                      73   : if civ_response_ok(rx_civ_msg) then catstatus:=74   // ok
                                                            else catstatus:=9999;

                      75 : if civ_response_ok(rx_civ_msg) then
                            begin
                             catstatus:=9998;
                             main_frequency:=pend_main;
                             sub_frequency:=pend_sub;
                             sub_known:=true;
                            end else
                            if mem_retry=0 then
                             begin
                              mem_retry:=1;     // TX may have just started: ask again
                              catstatus:=70;
                             end else  catstatus:=9999;  // errore


                      81   : if civ_response_ok(rx_civ_msg) then catstatus:=82   // ok
                                                            else catstatus:=9999;

                      83 : if civ_response_ok(rx_civ_msg) then
                            begin
                             catstatus:=9998;
                             main_mode:=sock_buffer[sock_buffer_rd_ptr].parameter;
                            end else  catstatus:=9999;  // errore



                      91   : if civ_response_ok(rx_civ_msg) then catstatus:=92   // ok
                                                            else catstatus:=9999;

                      93 : if civ_response_ok(rx_civ_msg) then
                            begin
                             catstatus:=9998;
                             sub_mode:=sock_buffer[sock_buffer_rd_ptr].parameter;
                            end else  catstatus:=9999;  // errore


                     101   : if civ_response_failure(rx_civ_msg) then catstatus:=9999
                                                                       else
                                    begin

                                     if (rx_civ_msg.cmd_code=$1C) and
                                        (rx_civ_msg.cmd_subcode=$00) then
                                      begin
                                       sock_buffer[sock_buffer_rd_ptr].parameter:=rx_civ_msg.payload[0];
                                       catstatus:=102;
                                      end else catstatus:=9999;
                                    end;


                     111 : if civ_response_ok(rx_civ_msg) then
                            begin
                             catstatus:=9998;
                             ptt_on:=sock_buffer[sock_buffer_rd_ptr].parameter>0;
                             ptt_by_cat:=ptt_on;
                             ptt_sock:=sock_buffer[sock_buffer_rd_ptr].aSock;
                            end else  catstatus:=9999;  // errore



                     121 : if civ_response_ok(rx_civ_msg) then catstatus:=122
                                 else catstatus := 9999; // errore
                     123 : catstatus:=124;       // dual watch off may be refused: go on
                     125     : if civ_response_ok(rx_civ_msg) then
                                  begin
                                   catstatus:=9998;
                                   op_mode:=op_split;
                                  end
                                 else catstatus := 9999; // errore


                     131 : if civ_response_ok(rx_civ_msg) then
                                 begin
                                  catstatus:=9998;
                                  sub_frequency:=sock_buffer[sock_buffer_rd_ptr].parameter;
                                 end else  catstatus:=9999;  // errore


                     1001   : if civ_response_ok(rx_civ_msg) then catstatus:=1002   // ok
                                                           else catstatus:=9999;
                     1003   : if civ_response_ok(rx_civ_msg) then
                                begin
                                 catstatus:=1004;   // ok
                                 sub_frequency:=sock_buffer[sock_buffer_rd_ptr].parameter;
                                 sub_known:=true;
                                end else catstatus:=9999;

                     1005   : if civ_response_ok(rx_civ_msg) then
                                begin
                                 catstatus:=9998;   // ok, MAIN selected
                                 sub_selected:=false;
                                 main_retry_at:=0;
                                end else catstatus:=9999;

                     1011   : if civ_response_ok(rx_civ_msg) then
                               begin
                                tone_hhz:=sock_buffer[sock_buffer_rd_ptr].parameter;
                                if catreturn1>0 then
                                 begin
                                  catstatus:=catreturn1;
                                  catreturn1:=catreturn2;
                                  catreturn2:=0
                                 end else catstatus:=9998;
                               end else catstatus:=9999;

                     1021 : if civ_response_failure(rx_civ_msg) then catstatus:=9999  // errore
                               else begin
                                 ptt_on:=rx_civ_msg.payload[0]>0;
                                 if ptt_on then
                                  begin
                                   catstatus:=5100;
                                   catreturn1:=1010;
                                   catreturn2:=5101;

                                  end                        // se in tx allora switch a sub
                                           else catstatus:=1022;

                               end;
                     1023   : if civ_response_ok(rx_civ_msg) then catstatus:=1024   // ok
                                                             else catstatus:=9999;

                     1025 : if civ_response_ok(rx_civ_msg) then
                               begin
                                catstatus:=9998;
                                tone_hhz:=sock_buffer[sock_buffer_rd_ptr].parameter;
                               end else  catstatus:=9999;  // errore


                     1031 : if civ_response_ok(rx_civ_msg) then
                             begin

                              tone_enabled:=sock_buffer[sock_buffer_rd_ptr].parameter>0;

                              if catreturn1>0 then
                               begin
                                catstatus:=catreturn1;
                                catreturn1:=catreturn2;
                                catreturn2:=0
                               end else catstatus:=9998;
                             end else catstatus:=9999;


                     1101  : if civ_response_failure(rx_civ_msg) then catstatus:=9999  // errore
                              else begin
                               if rx_civ_msg.payload[0]=$01 then
                                begin
                                 op_mode:=op_sat;
                                 catstatus:=9998;
                                end else
                                begin
                                  op_mode:=op_normal;
                                  catstatus:=1102;
                                end;
                              end;
                     1103  : if civ_response_failure(rx_civ_msg) then catstatus:=9999  // errore
                              else begin
                               if rx_civ_msg.cmd_subcode=$01 then op_mode:=op_split
                                                             else op_mode:=op_normal;
                                catstatus:=9998;
                              end;

                     5041 : if civ_response_failure(rx_civ_msg) then catstatus:=9999  // errore
                              else begin
                               sock_buffer[sock_buffer_rd_ptr].parameter:=
                                 bcd_to_int(p_freq_bcd(@rx_civ_msg.cmd_subcode),1);
                               catstatus:=5042;
                              end;

                     5043 : if civ_response_failure(rx_civ_msg) then catstatus:=9999  // errore
                              else begin
                               if rx_civ_msg.payload[0]>0 then
                               sock_buffer[sock_buffer_rd_ptr].parameter:=
                                   sock_buffer[sock_buffer_rd_ptr].parameter + 100;

                               catstatus:=5044;
                              end;

                     5051,5054,5057 : if civ_response_failure(rx_civ_msg) then
                             catstatus:=9999  // errore
                              else
                               begin
                                 sock_buffer[sock_buffer_rd_ptr].parameter
                                  :=bcd_to_int_rev(p_freq_bcd(@rx_civ_msg.payload[0]),2);
                                catstatus:=catstatus+1;
                               end;

                      5111 : begin
                               catstatus:=0;
                               if civ_response_ok(rx_civ_msg) then sub_selected:=false
                                  else main_retry_at:=GetTickCount64 + 2000;
                             end;

                      5201 : if civ_response_failure(rx_civ_msg) then catstatus:=9999
                              else
                               if rx_civ_msg.payload[0]=$01 then catstatus:=sat_next
                                                            else catstatus:=9999;

                      5198,5199 : if civ_response_ok(rx_civ_msg) then
                              begin
                               if catstatus=5198 then
                                begin
                                 sub_selected:=false;
                                 main_retry_at:=0;
                                end;
                               if catreturn1>0 then
                                begin
                                 catstatus:=catreturn1;
                                 catreturn1:=catreturn2;
                                 catreturn2:=0
                                end  else catstatus:=9998
                              end else
                              begin
                                catstatus:=9999;
                              end;
                     end;



                    end;

                end;
         end;




       end;

    end;
  point:=299;
end;



procedure TForm1.bt_connectClick(Sender: TObject);
var flags:TSerialFlags;
begin

  if ls1Active then
   begin

     cat_cs.Enter;                  // pause the CAT thread
     try
      release_radio;
      ls1_status:=false;            // first stop the reader, then close
      sleep(30);
      SerClose(serial_handler);
     finally
      cat_cs.Leave;
     end;
     bt_connect.Caption:='Connect';
     cb_port.Enabled:=true;
   end else
   begin
     try

      serial_handler:=SerOpen('\\.\'+cb_port.Text);
      if serial_handler>0 then
       begin
        Flags:= []; // none
        SerSetParams(serial_handler, 115200, 8, NoneParity, 1, Flags);
        cat_cs.Enter;
        try
         rx_rd_ptr:=rx_wr_ptr;
         rx_civ_sts:=0;
         ptt_on:=false;
         ptt_by_cat:=false;
         sub_selected:=false;
         sub_known:=false;
         com_lost:=false;
        finally
         cat_cs.Leave;
        end;
        ls1_status:=true;

        // chiedo alla radio il modo operativo
        hamlib_add_opcode(1100,nil,0);

       end else
       begin
         application.MessageBox('Error opening serial port','ERROR',MB_ICONEXCLAMATION);
         exit;
       end;
     except
       application.MessageBox('Error opening serial port','ERROR',MB_ICONEXCLAMATION);
       exit;
     end;
     cb_port.Enabled:=false;
     bt_connect.Caption:='Disconnect';
     save_com_port;
   end;

end;

procedure TForm1.bt_RXClick(Sender: TObject);
begin
 e_resp.Text:='';
  hamlib_add_opcode(110,nil,0);
end;

procedure TForm1.cb_txprmChange(Sender: TObject);
begin
  if cb_txprm.Checked then
   begin
    form1.Height:=Scale96ToForm(195);
    formstyle:=fsSystemStayOnTop
   end else
   begin
     form1.Height:=Scale96ToForm(67);
     formstyle:=fsNormal
   end;
end;

procedure THamlibThread.Execute;
var st,rd:integer;
    idle:boolean;
begin
 while (not Terminated) do
  begin
    idle:=true;
    cat_cs.Enter;
    try
     try
      st:=catstatus;
      rd:=sock_buffer_rd_ptr;
      hamlib_process;
      cat_process;
      idle:=(st=catstatus) and (rd=sock_buffer_rd_ptr);
     except
      // never let an exception stop the CAT thread: drop the command in progress
      if sock_buffer_wr_ptr<>sock_buffer_rd_ptr then
       begin
        hamlib_answer('RPRT -7');
        hamlib_done;
       end else catstatus:=0;
     end;
    finally
     cat_cs.Leave;
    end;
    // nothing changed: wait for a command or for data from the radio
    if idle then work_event.WaitFor(20);
  end;
end;

procedure TserThread.Execute;
begin
 while not Terminated do
  begin
    if ls1Active then ls1RxData(nil)
                 else sleep(20);
  end;
end;

begin

 rx_wr_ptr:=0;
  rx_rd_ptr:=0;

  rx_civ_ptr:=0;
  rx_civ_sts:=0;

  agg_mem:=false;

  hamlibsts:=0;
  catstatus:=0;
  catreturn1:=0;
  catreturn2:=0;

  sock_buffer_rd_ptr:=0;
  sock_buffer_wr_ptr:=0;

  sub_frequency:=145671210;
  main_frequency:=435678123;

  main_mode:=101;
  sub_mode:=100;

  civ_prepare_1a07(chn_num,main_frequency,sub_frequency);

  hamlib_timeout:=0;

  cat_cs:=SyncObjs.TCriticalSection.Create;
  queue_cs:=SyncObjs.TCriticalSection.Create;
  work_event:=TEvent.Create(nil,false,false,'');
  replies:=TStringList.Create;
  rx_lines:=TStringList.Create;
  meter_new:=false;
  meter_pending:=false;
  sub_known:=false;
  sub_selected:=false;
  main_retry_at:=0;
  mem_retry:=0;
  sat_next:=0;
  ptt_by_cat:=false;
  ptt_sock:=nil;
  com_lost:=false;

  cicli:=0;

  ptt_on:=false;
  op_mode:=op_normal;

  ls1_status:=false;


  point:=0;

  tone_hhz:=670;
  tone_enabled:=false;


 ser_thread:=TserThread.Create(true);
 ser_thread.Start;

 hamlib_thread:=THamlibThread.Create(true);

 hamlib_thread.Start;

end.

