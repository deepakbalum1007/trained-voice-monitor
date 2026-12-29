`timescale 1ns/1ps
// Prototype top-level. Configuration pins will later become bus registers.
module voice_monitor (
    input wire clk, reset, flush, enable,
    input wire feature_valid,
    output wire feature_ready,
    input wire signed [15:0] feature_data,
    input wire feature_last,
    input wire weight_write,
    input wire [10:0] weight_address,
    input wire signed [7:0] weight_data,
    input wire bias_write,
    input wire [5:0] bias_address,
    input wire signed [15:0] bias_data,
    output wire config_ready, busy, frame_error,
    output wire [15:0] score,
    output wire score_valid,
    input wire score_ready,
    input wire [3:0] average_shift,
    input wire [15:0] threshold_low, threshold_high,
    output wire [15:0] average,
    output wire average_valid, alert
);
    gru_core core (
        .clk(clk), .reset(reset), .flush(flush), .enable(enable),
        .feature_valid(feature_valid), .feature_ready(feature_ready),
        .feature_data(feature_data), .feature_last(feature_last),
        .weight_write(weight_write), .weight_address(weight_address), .weight_data(weight_data),
        .bias_write(bias_write), .bias_address(bias_address), .bias_data(bias_data),
        .config_ready(config_ready), .busy(busy), .frame_error(frame_error),
        .score(score), .score_valid(score_valid), .score_ready(score_ready)
    );
    average_alert smoother (
        .clk(clk), .reset(reset), .flush(flush),
        .score_valid(score_valid && score_ready), .score(score),
        .average_shift(average_shift), .threshold_low(threshold_low),
        .threshold_high(threshold_high), .average(average),
        .average_valid(average_valid), .alert(alert)
    );
endmodule
