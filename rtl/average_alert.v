`timescale 1ns/1ps
module average_alert (
    input wire clk,
    input wire reset,
    input wire flush,
    input wire score_valid,
    input wire [15:0] score,
    input wire [3:0] average_shift,
    input wire [15:0] threshold_low,
    input wire [15:0] threshold_high,
    output reg [15:0] average,
    output reg average_valid,
    output reg alert
);
    // Q1.15: 0 = zero, 32768 = one. Clamp out-of-range scores.
    wire [15:0] bounded_score;
    assign bounded_score = (score > 16'd32768) ? 16'd32768 : score;

    reg primed;
    reg signed [16:0] difference;
    reg signed [16:0] correction;
    reg signed [17:0] candidate;
    reg [15:0] next_average;

    always @* begin
        difference = $signed({1'b0, bounded_score})
                   - $signed({1'b0, average});
        // Arithmetic shift rounds negative corrections toward minus infinity.
        correction = difference >>> average_shift;
        candidate = $signed({2'b00, average})
                  + $signed({correction[16], correction});
        if (!primed)
            next_average = bounded_score;
        else if (candidate < 0)
            next_average = 16'd0;
        else if (candidate > 18'sd32768)
            next_average = 16'd32768;
        else
            next_average = candidate[15:0];
    end

    always @(posedge clk) begin
        if (reset || flush) begin
            average <= 16'd0;
            average_valid <= 1'b0;
            primed <= 1'b0;
            alert <= 1'b0;
        end else begin
            average_valid <= 1'b0;
            if (score_valid) begin
                average <= next_average;
                average_valid <= 1'b1;
                primed <= 1'b1;
                if (!alert && next_average < threshold_low)
                    alert <= 1'b1;
                else if (alert && next_average >= threshold_high)
                    alert <= 1'b0;
            end
        end
    end
endmodule
