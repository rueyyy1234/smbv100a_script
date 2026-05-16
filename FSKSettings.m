classdef FSKSettings < handle
    %FSKSETTINGS Create a handle to store FSK settings

    properties
        Data         = []
        ExpandedData = []
        LowFreq     {mustBePositive} = [] % Hz
        HighFreq    {mustBePositive} = [] % Hz
        CarrierFreq {mustBePositive} = [] % Hz
        BitNo       {mustBeInteger}  = 0  % Total bits
        SymRate     {mustBePositive} = [] % bps
        SampNo      {mustBePositive} = [] % Sampling number (samples per symbol)
                                          % Larger number = higher
                                          % definition
        SampFreq    {mustBePositive} = [] 
        ShowWave    logical          = false
        Description {mustBeTextScalar} = ''
        IQInfo = struct(     ...
            'IData',[],      ...
            'QData',[],      ...
            'IQData',[],     ...
            'SampLen',[],  ...
            'RMS',0         ...
            )
        CtrlInfo = struct(     ...
            'MarkerList',struct('One',[],'Two',[])...
            )
        File = struct( ...
            'Waveform', struct( ...
            'RmtPath', '', ...
            'FileName', '', ...
            'FileSize', 0, ...
            'SaveLocal', false ...
            ) ...
            )


    end

    methods
        function obj = FSKSettings()
            %FSKSettings Construct an instance of this class
        end

        function set.Data(obj,val)
            if any(val ~= 0 & val ~= 1)
                error('Value must contain only 0 or 1.');
            end
            if ~(isvector(val) && (size(val,1)==1 || size(val,2)==1))
                error('Data must be a 1xN or Nx1 vector.');
            end
            obj.Data = val;
        end

    end
end
