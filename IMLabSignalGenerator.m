classdef IMLabSignalGenerator < handle
    %IMLABSIGNALGENERATOR Create class to control Vector Signal Generator over TCP/IP
    %
    %   vsg = VectorSignalGenerator(DeviceName)
    %

    properties
        DeviceName % VSG device name
        InstrHnd
    end
    properties  (Constant)
        RemoteWvPath = '/var/user/matlab/waveform/'
        Port = 5025
    end

    methods
        function obj = IMLabSignalGenerator(varargin)
            %IMLABSIGNALGENERATOR Constructer. Connects to VSG

            if(nargin == 0)
                return
            end
            obj.DeviceName = varargin{1};
        end

        function [sts, res] = TCPIPConnect(obj)
            %CONNECT Initialize connection
            sts = false;
            res = '';

            if( ~license( 'checkout', 'instr_control_toolbox' ) )
                error( 'Instrument Control Toolbox is not available.' );
            end

            try
                res = tcpclient (obj.DeviceName,obj.Port);
            catch err
                warning ('Connection failed');
                warning(err.message);
                return;
            end
            obj.InstrHnd = res;

            while(1)
                [sts, ~] = obj.sendQuery('*IDN?');
                if(~sts),break,end

                [sts, ~] = obj.sendQuery('*OPT?');
                if(~sts),break,end

                % [sts, ~] = obj.sendCommand('*RST' );
                % if(~sts), break, end

                [sts, errCnt] = obj.readErrorQueue();
                i = 'y';
                if(errCnt > 0)
                    i = input('Continue?(y/n): ','s');
                end
                if(~(isequal(i,'y') || isequal(i,'Y')))
                    break
                end

                sts = true;
                disp('Instrument connected.')
                break;
            end
            if(~sts)
                delete(obj.InstrHnd);
                error('Instrument connection failed.')
            end

        end

        function [sts, res] = sendQuery(obj, payload)
            %SENDQUERY Send query message
            sts = false;

            if(isempty(obj.InstrHnd))
                warning("Instrument not connected.")
                return
            end

            % Query instrument
            res = writeread(obj.InstrHnd, payload);

            dstr = datetime('now','Format','HH:mm:ss');
            fprintf("[%s] Query   : %s\n", dstr, payload)
            fprintf("[%s] Response: %s\n", dstr, res)
            sts = true;
        end

        function sts = sendCommand(obj, payload)
            %SENDCOMMAND Send command
            % is string or char
            sts = false;

            if(isempty(obj.InstrHnd))
                warning("Instrument not connected.")
                return
            end

            try
                % Send command
                writeline( obj.InstrHnd, payload );
                % Read last error(response)
                res = writeread (obj.InstrHnd, 'SYST:ERR?'); % Check for error
                dstr = datetime('now','Format','HH:mm:ss');
                fprintf("[%s] Command: %s\n", dstr, payload)
                fprintf("[%s] Response: %s\n", dstr, res)
            catch err
                warning("Send command failed.")
                warning(err.message)
                return
            end

            if (~isequal(res(1),'0')),return,end

            sts = true;
        end

        function [sts, errCnt] = readErrorQueue(obj)
            % READERRORQUEUE Read instrument error queue

            sts = false;
            errCnt = 0;
            res = ' ';

            while res(1) ~= '0'
                [stat, res] = obj.sendQuery ('SYST:ERR?');
                if (~stat)
                    errCnt = errCnt + 1;
                    return;
                end
                if (res(1) ~= '0')
                    errCnt = errCnt + 1;
                end
            end

            if (errCnt == 0)
                sts = true;
            end
        end

        function sts = transferWvFile(obj,S)
            % TRANSFERWVFILE Transfer .wv file to instrument.
            sts = false;

            if(isempty(obj.InstrHnd))
                warning("Instrument not connected.")
                return
            end

            % Open and read waveform file
            f =  fopen(S.File.Waveform.FileName, 'rb');
            if (f < 0)
                warning("Could not read %s", S.File.Waveform.FileName)
                return
            end

            rawdata = fread(f);
            % :MMEMory:DATA <Filename>, <BinaryBlock>
            % <BinaryBlock> : #<number><length_entry><data>

            % <Filename>
            fName = sprintf("%s%s",S.File.Waveform.RmtPath, S.File.Waveform.FileName);

            % <BinaryBlock>
            num = length(num2str(S.File.Waveform.FileSize)); % <number>
            if num > 9
                num = ['(', num2str(num), ')'];
            else
                num = num2str(num);
            end

            lenEnt = num2str(S.File.Waveform.FileSize);      % <length_entry>
            BinBlk = sprintf("#%s%s", num, lenEnt);
            cmd = sprintf(":MMEM:DATA '%s',%s", fName, BinBlk);

            try
                write(obj.InstrHnd, cmd);      % Command header
                write(obj.InstrHnd, rawdata,'uint8');  % Raw data
                write(obj.InstrHnd, 13, "uint8");  % CR
                write(obj.InstrHnd, 10, "uint8");  % LF
            catch err
                warning("Transfer file failed.")
            end
            fclose(f);

            if (~S.File.Waveform.SaveLocal)
                delete(S.File.Waveform.FileName)
            end

            % Read error
            [sts,~]= obj.readErrorQueue();
            if(~sts),return,end

            % Load file
            sts = obj.loadARBWvFile(S);
        end

        function sts = showRemoteFiles(obj)
            %SHOWREMOTEFILES Display waveform, data list and control list files on instrument
            sts = false;

            if(isempty(obj.InstrHnd))
                warning("Instrument not connected.")
                return
            end

            paths = {obj.RemoteWvPath};

            for i = 1:numel(paths)
                p = paths{i};
                q = sprintf("MMEM:CAT? '%s'",p);
                dstr = datetime('now','Format','HH:mm:ss');
                fprintf("[%s] Query: %s\n", dstr, q)

                % Query instrument
                res = writeread( obj.InstrHnd, q );

                % Parse response
                exp = '([^"]+\.wv),BIN,([0-9]+)';
                tkn = regexp(res,exp,'tokens');

                if(~isempty(tkn))
                    cellfun(@obj.parseShowFileRes,tkn);
                end
            end
        end

        function sts = deleteRemoteWvFile(obj,fname)
            % DELETEREMOTEWVFILE Delete waveform file on instrment storage.

            fp = sprintf("%s%s",obj.RemoteWvPath,fname);
            cmd = sprintf("MMEM:DEL '%s'",fp);

            sts = obj.sendCommand(cmd);
        end

        function sts = generateFSKWvFile(obj, S)
            % GENERATEFSKWAVEFILE Generate Binary FSK signal in .wv file format.

            sts = false;

            % Check mandotary field
            f = ["LowFreq","HighFreq","SymRate"];
            for idx = 1:numel(f)
                if(~isprop(S,f(idx))),return,end
            end
            sts = obj.initFSKStruct(S);
            if (~sts)
                warning("FSKSettings parameter error")
                return
            end

            % Generate marker (output trigger)
            sts = obj.genMarker(S);
            if (~sts)
                warning("Generate marker error.")
                return
            end

            % Initialize file enviroment
            sts = obj.initWvFileEnv(S);
            if (~sts)
                warning("Generate file name error.")
                return
            end

            sts = obj.initIQInfo(S);
            if (~sts)
                warning("IQInfo parameter error.")
                return
            end

            % Plot FSK Signal (Optional)
            if(S.ShowWave)
                obj.plotWave(S)
            end

            S.IQInfo = rmfield(S.IQInfo,{'IData','QData'}); % Free memory?

            % Generate .wv file
            sts = obj.genWvFile(S);
            if (~sts)
                warning("Generate .wv file failed.")
                return
            end
        end


        function sts = generateModFile(~, S)
            % GENERATEMODFILE Generate data list and control list file

            sts = false;

            % Check mandotary field
            f = ["LowFreq","HighFreq","SymRate"];
            for idx = 1:numel(f)
                if(~isprop(S,f(idx))),return,end
            end
            sts = obj.initFSKStruct(S);
            if (~sts)
                warning("FSKSettings parameter error")
                return
            end

            % Generate marker (output trigger)
            sts = obj.genMarker(S);
            if (~sts)
                warning("Generate marker error.")
                return
            end

            % Initialize file enviroment
            sts = obj.initModFileEnv(S);
            if (~sts)
                warning("Generate file name error.")
                return
            end


            sts = obj.genDListFile(S);
            if(~sts)
                warning('Generate data list file failed.')
                return
            end

            sts = obj.genCListFile(S);
            if(~sts)
                warning('Generate control list file failed.')
                return
            end

            sts = true;
        end

        function plotWave(~, S)
            % PLOTWAVE Plot wave
            % Static method

            t = (0:length(S.ExpandedData)-1)./S.SampFreq;

            I_sig = S.IQInfo.IData .* cos(2*pi*S.CarrierFreq.*t);
            Q_sig = S.IQInfo.QData .* sin(2*pi*S.CarrierFreq.*t);
            fsk_sig = I_sig - Q_sig;

            figure
            tiledlayout("vertical")
            nexttile
            plot(t,fsk_sig);grid on
            title('FSK Signal')
            nexttile
            plot(t,S.IQInfo.IData);grid on
            title('I-Phase Signal')
            nexttile
            plot(t,S.IQInfo.QData);grid on
            title('Q-Phase Signal')
            xlabel('Time (s)')
        end

        function dt = datechar(~)
            % DATECHAR Return current date in charactor vector
            % Static method
            dt = convertStringsToChars(string(datetime("now","Format","uuuu-MM-dd")));
        end

        function t = timechar(~)
            % TIMECHAR Return current time in charactor vector
            % Static method
            t = convertStringsToChars(string(datetime("now","Format","HH:mm:ss")));
        end
    end

    methods(Access=private)
        function sts = initFSKStruct(~,S)
            % INITFSKSTRUCT Initialize FSKSettings structure.
            % Private method

            sts = false;
            % Check input arguments
            if(S.LowFreq >= S.HighFreq),return,end
            if(isprop(S,'Data'))
                if(isempty(S.Data)) % Data is empty - generate random number
                    S.Data = randi([0 1],1,S.BitNo);
                else % Data is not empty - calculcate bit number
                    S.BitNo = length(S.Data);
                end
            else
                return % Parameter error
            end
            S.SampFreq = S.SampNo*S.HighFreq;
            cps = round(S.LowFreq/S.SymRate); % cycles per symbol: how many times the carrier chould repeat for one symbol
            S.ExpandedData = repelem(S.Data,cps*S.SampNo); % for generating IQ signal
            sts = true;
        end


        function sts = genMarker(~, S)
            % GENMARKER Generate marker array based on data.
            % Private method
            %
            % Array format is as follows:
            %
            % [POSITION_1     VALUE_1]
            % [POSITION_2     VALUE_2]
            % [POSITION_3     VALUE_3]
            %            ....
            %

            d = S.ExpandedData;
            triggerOne = d & [d(1),~d(1:end-1)];
            triggerZero = -(~d & [~d(1), d(1:end-1)]);
            val = triggerZero + triggerOne;

            % Create position array
            pos = 0:length(val)-1;
            pos = abs(pos .* val);
            pos = [0,pos(pos>0)];

            % Create output level array
            val = val(val ~= 0);
            val = (val + 1) ./2 ;
            mk = zeros(length(val),2);
            mk(:,1) = pos';
            mk(:,2) = val';
            S.CtrlInfo.MarkerList.One = mk;
            S.CtrlInfo.MarkerList.Two = []; % Reserve for LSK

            sts = true;
        end

        function sts = initWvFileEnv(obj, S)
            %INITWVFILEENV Initilize data list and control list file enviroment
            % Private method

            S.File.Waveform.FileName = ...
                sprintf("fsk_%s.wv",datetime('now','Format','ddMMyy_HHmmss'));
            S.File.Waveform.FileName = convertStringsToChars(S.File.Waveform.FileName);
            S.File.Waveform.RmtPath = obj.RemoteWvPath;
            sts = true;
        end

        function sts = initIQInfo(obj, S)
            % %INITIQINFO Initialize IQInfo structure
            % Private method

            % Generate FSK I/Q data
            try
                t = (0:length(S.ExpandedData)-1)./S.SampFreq;
 
                data_1 = logical(S.ExpandedData);
                data_0 = (~data_1);
                scale_0 = 1;
                scale_1 = 1/1.5;
                
                freq_int_0 = data_0;
                freq_int_1 = data_1;

                % f = 1/(2*pi);
                % delta = 0.07;
                % figure
                % y = (1/atan(1/delta))*atan(sin(2*pi*t*f)/delta);
                % plot(t, y)

                fc = 40000;
                [b,a] = butter(4,fc/(S.SampFreq/2));
                freqDev_0 = freq_int_0.*(S.LowFreq - S.CarrierFreq); % Frequency deviation when data = 0
                freqDev_1 = freq_int_1.*(S.HighFreq - S.CarrierFreq); % Frequency deviation when data = 1

                phi = pi/2;
                I_0 = scale_0.*data_0.*cos(2*pi*freqDev_0.*t + phi);
                Q_0 = scale_0.*data_0.*sin(2*pi*freqDev_0.*t + phi);
                I_1 = scale_1.*data_1.*cos(2*pi*freqDev_1.*t + phi);
                Q_1 = scale_1.*data_1.*sin(2*pi*freqDev_1.*t + phi);

                S.IQInfo.IData = single(I_0+I_1);
                S.IQInfo.QData = single(Q_0+Q_1);
                if false
                    figure
                    plot(S.IQInfo.IData);
                    hold on
                    plot(filter(b,a,S.IQInfo.IData));
                    hold off

                    figure
                    plot(S.IQInfo.QData);
                    hold on
                    plot(filter(b,a,S.IQInfo.QData));
                    hold off
                end
                S.IQInfo.IData = filter(b,a,S.IQInfo.IData);
                S.IQInfo.QData = filter(b,a,S.IQInfo.QData);
            catch err
                sts = false;
                warning("FSK Modulation failed.")
                warning(err.message)
                return
            end
            % Build marker string
            S.CtrlInfo.MarkerList.One = ...
                obj.buildMarkerString(S.CtrlInfo.MarkerList.One);
            S.CtrlInfo.MarkerList.Two = ...
                obj.buildMarkerString(S.CtrlInfo.MarkerList.Two);

            % Build IQ data. Format: IQIQIQ...
            S.IQInfo.SampLen = length(S.IQInfo.IData);

            IQData = single(zeros(1, 2*S.IQInfo.SampLen));
            IData = S.IQInfo.IData;
            QData = S.IQInfo.QData;
            IQData(1:2:end) = single(IData);
            IQData(2:2:end) = single(QData);

            S.IQInfo.IQData = IQData;

            S.IQInfo.RMS = rms(S.IQInfo.IQData);

            % Range is 16 bits for the analog outputs
            % +1.0 ---> +32767
            %  0.0 --->      0
            % -1.0 ---> -32767
            S.IQInfo.IQData = floor((S.IQInfo.IQData *32767+0.5));
            sts = true;

        end

        function sts = genWvFile(obj, S)
            % GENWVFILE Generate .wv file base on IQInfo
            % Private method

            sts = false;

            f = fopen(S.File.Waveform.FileName,'wb');
            if (f < 0)
                return;
            end

            try
                % The header tag must always be the very first one in the file.
                % 'SMU-WV': Waveform file
                % No checksum is used
                fprintf (f, '%s','{TYPE: SMU-WV, 0}' );

                % Insert comment
                if (isprop(S,'Description') && ~isequal(S.Description,''))
                    fprintf (f, '%s','{COMMENT: ',S.Description,'}' );
                end

                % The level offset tag for RMS and Peak offset in dB related to full scale.
                % The full scale is 1.0 for the envelope (IQ vector length).
                peak = 1;
                fprintf (f, '%s','{LEVEL OFFS: ',num2str(20*log10(1.0/S.IQInfo.RMS)),...
                    ', ',num2str(20*log10(1.0/peak)),'}' );

                % Print date and time (optional)
                szDate    = obj.datechar();
                szTime    = obj.timechar();
                date_time = ['{DATE: ' szDate ';' szTime '}'];
                fprintf (f, '%s', date_time);

                % Mandotary field
                fprintf (f, '%s','{CLOCK: ', num2str(S.SampFreq),'}' );
                fprintf (f, '%s','{SAMPLES: ', num2str(S.IQInfo.SampLen),'}' );
                % Print marker list (optional)
                fprintf (f, '%s','{CONTROL LENGTH: ',num2str(S.IQInfo.SampLen),'}');
                fprintf (f, '%s','{CLOCK MARKER: ', num2str(S.SampFreq),'}' );
                if (isfield(S.CtrlInfo.MarkerList,'One') && ~isempty(S.CtrlInfo.MarkerList.One))
                    fprintf (f, '%s','{MARKER LIST 1: ',S.CtrlInfo.MarkerList.One,'}' );
                end
                if (isfield(S.CtrlInfo.MarkerList,'Two') && ~isempty(S.CtrlInfo.MarkerList.Two))
                    fprintf (f, '%s','{MARKER LIST 2: ',S.CtrlInfo.MarkerList.Two,'}' );
                end

                % Write waveform tag
                len = num2str(4 * S.IQInfo.SampLen + 1);
                fprintf(f, '{WAVEFORM-%s:#', len);
                fwrite (f, S.IQInfo.IQData, 'int16');
                fprintf (f, '}' );

            catch err
                fclose(f);
                delete(S.File.Waveform.FileName)
                warning(err.message)
                return;
            end

            papr  = 20*log10(1/S.IQInfo.RMS); % Peak value is 1
            p = dir(S.File.Waveform.FileName);
            S.File.Waveform.FileSize = p.bytes;
            fprintf('================ Waveform File Info ================\n');
            fprintf('  Samples     : %s\n', num2str(S.IQInfo.SampLen));
            fprintf('  Clock Freq  : %s\n', obj.convertHzString(S.SampFreq));
            fprintf('  RMS Level   : %.5f\n', S.IQInfo.RMS);
            fprintf('  PAPR        : %.5f dB\n', papr);
            fprintf('  File Name   : %s\n', S.File.Waveform.FileName);
            fprintf('  File Size   : %s\n', obj.convertByteString(S.File.Waveform.FileSize));
            fprintf('  Remote Path : %s\n', S.File.Waveform.RmtPath);
            fprintf('====================================================\n');

            fclose  (f);

            sts = true;
        end


        function sts = loadARBWvFile(obj,S)
            % LOADARBWVFILE Load .wv file from instrument storage to ARB
            % Private method

            fp = sprintf("%s%s",...
                obj.RemoteWvPath,...
                S.File.Waveform.FileName);

            % Load waveform file
            cmd = sprintf("BB:ARB:WAV:SEL '%s'",fp);
            sts = obj.sendCommand(cmd);
            if (~sts),return,end

            % Select baseband frequency
            f = obj.convertHzString(S.CarrierFreq);
            cmd = sprintf("FREQ %s",f);
            sts = obj.sendCommand(cmd);
            if (~sts),return,end

            % Set marker mode to 'unchanged'
            % :BB:ARBitrary:TRIGger:OUTPut<ch>:MODE
            cmd = "BB:ARB:TRIG:OUTP:MODE UNCH";
            sts = obj.sendCommand(cmd);
            if (~sts),return,end

        end

        function dstr = buildDataString(~, S)
            % BUILDDATASTRING Convert data array to string
            % Private method

            if isempty(S.Data)
                dstr = '';
                return
            end

            dstr = sprintf('%s', string(S.Data));
        end

        function mstr = buildMarkerString(~, marray)
            % BUILDMARKERSTRING Convert marker array to string
            % Private method

            if isempty(marray)
                mstr = '';
                return
            end
            mstr = sprintf('%u:%u;', marray.');
            % Remove ending ';'
            mstr(end) = [];
        end

        function parseShowFileRes(~,tkn)
            % PARSESHOWFILERES Parse respond of "show files" command
            % Private method

            fname = tkn(1);
            fsz = tkn(2);
            dstr = datetime('now','Format','HH:mm:ss');
            fprintf("[%s] File: %s, Size: %s\n",dstr,fname,fsz)
        end

        function str = convertByteString(~,fsz)
            % CONVERTBYTESTRING Convert byte to string
            % Private method

            if fsz < 1024
                str = sprintf('%u B', fsz);
            elseif fsz < 1024^2
                str = sprintf('%.2f kB', fsz / 1024);
            else
                str = sprintf('%.2f MB', fsz / 1024^2);
            end
        end

        function str = convertHzString(~,hz)
            % CONVERTHZSTRING Convert Hz to string
            % Private method

            if hz < 1e3
                str = sprintf('%u Hz', hz);
            elseif hz < 1e6
                str = sprintf('%.3f kHz', hz / 1e3);
            elseif hz < 1e9
                str = sprintf('%.3f MHz', hz / 1e6);
            else
                str = sprintf('%.3f GHz', hz / 1e9);
            end
        end

    end
end