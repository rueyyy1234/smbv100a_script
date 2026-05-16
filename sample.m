clear;clc

devName = ''; % removed for security concerns; define per usage

vsg = IMLabSignalGenerator(devName);
fsk = FSKSettings;
fsk.LowFreq = 42.5e3;     % Hz
fsk.HighFreq = 85e3;      % Hz
fsk.CarrierFreq = 63750;  % Hz
fsk.SampNo = 50;          % samples per high frequency symbol
fsk.SymRate = 4250;       % bps
fsk.Data = [0 1 1 0 1 0]; % Bit sequence
fsk.ShowWave = true;      % Show generated wave
fsk.Description = sprintf('samp no. %s, %s bps, %s Hz', ...
    num2str(fsk.SampNo),num2str(fsk.SymRate), num2str(fsk.CarrierFreq)); % Optional
fsk.File.Waveform.SaveLocal = false;

sts = vsg.generateFSKWvFile(fsk);
if (~sts) ,error('Generate file error'),end

sts = vsg.TCPIPConnect();
if (~sts) ,error('Connection error'),end
 
sts = vsg.transferWvFile(fsk);
if (~sts) ,error('Transfer file error'),end
 
fprintf("Run time: %d\n",fsk.BitNo/fsk.SymRate);
fprintf("%.3f Mb samples\n",(fsk.SampNo * fsk.BitNo)/1e6);

% vsg.showRemoteFiles();

% vsg.deleteRemoteWvFile('fsk_rand_141025_135207.wv');
