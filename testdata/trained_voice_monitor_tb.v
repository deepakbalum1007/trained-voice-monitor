`timescale 1ns/1ps
module trained_voice_monitor_tb;
    reg clk=0;
    always #50 clk=~clk; // 10 MHz simulation clock; no physical timing claim.
    reg reset,flush,enable,feature_valid,feature_last;
    reg signed [15:0] feature_data;
    wire feature_ready;
    reg weight_write,bias_write;
    reg [10:0] weight_address;
    reg [5:0] bias_address;
    reg signed [7:0] weight_data;
    reg signed [15:0] bias_data;
    wire config_ready,busy,frame_error;
    wire [15:0] score,average;
    wire score_valid,average_valid,alert;
    reg score_ready;
    reg [3:0] average_shift;
    reg [15:0] threshold_low,threshold_high;
    reg signed [7:0] weights [0:1167];
    reg signed [15:0] biases [0:48];
    reg signed [15:0] features [0:1199];
    reg [15:0] expected_scores [0:149];
    reg signed [15:0] expected_hidden [0:2399];
    integer cycles=0,last_accept,frame,i,j;
    integer failures=0,checks=0;
    reg [15:0] reference_average;
    reg reference_alert,primed;
    reg signed [16:0] difference,correction;
    reg [15:0] held_score;
    always @(posedge clk) cycles=cycles+1;

    voice_monitor dut (
        .clk(clk),.reset(reset),.flush(flush),.enable(enable),
        .feature_valid(feature_valid),.feature_ready(feature_ready),
        .feature_data(feature_data),.feature_last(feature_last),
        .weight_write(weight_write),.weight_address(weight_address),.weight_data(weight_data),
        .bias_write(bias_write),.bias_address(bias_address),.bias_data(bias_data),
        .config_ready(config_ready),.busy(busy),.frame_error(frame_error),
        .score(score),.score_valid(score_valid),.score_ready(score_ready),
        .average_shift(average_shift),.threshold_low(threshold_low),
        .threshold_high(threshold_high),.average(average),
        .average_valid(average_valid),.alert(alert)
    );

    task require_file;
        input [8*128-1:0] filename;
        integer fd;
        begin
            fd=$fopen(filename,"r");
            if(fd==0) begin
                $display("FAIL: missing %0s; copy all five exported HEX files into this folder",filename);
                $finish;
            end
            $fclose(fd);
        end
    endtask

    task verify;
        input condition;
        input [8*100-1:0] message;
        begin
            checks=checks+1;
            if(condition !== 1'b1) begin
                failures=failures+1;
                $display("FAIL frame %0d: %0s",frame,message);
            end
        end
    endtask

    initial begin
        reset=1;flush=0;enable=0;feature_valid=0;feature_last=0;feature_data=0;
        weight_write=0;bias_write=0;weight_address=0;bias_address=0;
        weight_data=0;bias_data=0;score_ready=0;
        average_shift=2;threshold_low=16384;threshold_high=19660;
        reference_average=0;reference_alert=0;primed=0;frame=-1;
        require_file("trained_weights.hex");require_file("trained_biases.hex");
        require_file("rtl_features.hex");require_file("rtl_expected_scores.hex");
        require_file("rtl_expected_hidden.hex");
        $readmemh("trained_weights.hex",weights);
        $readmemh("trained_biases.hex",biases);
        $readmemh("rtl_features.hex",features);
        $readmemh("rtl_expected_scores.hex",expected_scores);
        $readmemh("rtl_expected_hidden.hex",expected_hidden);
        repeat(2) @(negedge clk);
        reset=0;
        #1;verify(config_ready,"configuration ready");
        for(i=0;i<1168;i=i+1) begin
            @(negedge clk);weight_write=1;weight_address=i;weight_data=weights[i];
        end
        @(negedge clk);weight_write=0;
        for(i=0;i<49;i=i+1) begin
            @(negedge clk);bias_write=1;bias_address=i;bias_data=biases[i];
        end
        @(negedge clk);bias_write=0;enable=1;
        for(frame=0;frame<150;frame=frame+1) begin
            score_ready=0;
            for(i=0;i<8;i=i+1) begin
                @(negedge clk);
                verify(feature_ready,"ready for input transfer");
                feature_valid=1;feature_data=features[frame*8+i];feature_last=(i==7);
                @(posedge clk);#1;
                verify(!frame_error,"well-formed frame accepted");
                if(i==7) last_accept=cycles;
            end
            @(negedge clk);feature_valid=0;
            while(!score_valid) begin @(posedge clk);#1;end
            verify(cycles-last_accept==1315,"latency is 1315 cycles");
            verify(score === expected_scores[frame],"score matches independent Python integer model");
            for(j=0;j<16;j=j+1)
                verify(dut.core.hidden[j] === expected_hidden[frame*16+j],
                       "hidden value matches independent Python integer model");
            // Exercise output stalls without modifying call memory or averaging twice.
            held_score=score;
            if(frame%13==0) repeat(3) begin
                @(posedge clk);#1;
                verify(score_valid && score===held_score && !feature_ready && !average_valid,
                       "score held correctly during output backpressure");
            end
            if(!primed) reference_average=expected_scores[frame];
            else begin
                difference=$signed({1'b0,expected_scores[frame]})-$signed({1'b0,reference_average});
                correction=difference >>> 2;
                reference_average=reference_average+correction;
            end
            primed=1;
            if(!reference_alert && reference_average<threshold_low) reference_alert=1;
            else if(reference_alert && reference_average>=threshold_high) reference_alert=0;
            @(negedge clk);score_ready=1;
            @(posedge clk);#1;
            verify(average_valid && average===reference_average,"running average correct");
            verify(alert===reference_alert,"hysteresis alert correct");
            verify(!score_valid && !busy,"ready for next frame");
        end
        @(negedge clk);flush=1;
        @(posedge clk);#1;
        verify(!score_valid && !average_valid && !busy && !alert && average==0,
               "new-call flush clears outputs and controller");
        for(j=0;j<16;j=j+1)
            verify(dut.core.hidden[j]===16'sd0,"new-call flush clears hidden state");
        if(failures==0) begin
            $display("PASS: trained GRU matches Python: 150 frame scores and 2400 hidden values");
            $display("PASS: averaging, alerts, output stalls and flush; %0d checks",checks);
            $display("Arithmetic latency: 1315 cycles = 131.5 us at the simulated 10 MHz clock");
        end else $display("FAIL: %0d of %0d checks failed",failures,checks);
        $finish;
    end
    initial begin
        #100000000;
        $display("FAIL: timeout waiting for trained RTL simulation");
        $finish;
    end
endmodule
