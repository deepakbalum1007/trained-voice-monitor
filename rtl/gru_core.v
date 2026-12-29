`timescale 1ns/1ps
// 8 inputs, 16 hidden values; reset-before GRU; one shared 16x16 multiplier.
module gru_core (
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
    output wire config_ready,
    output wire busy,
    output reg frame_error,
    output reg [15:0] score,
    output reg score_valid,
    input wire score_ready
);
    localparam IDLE=0, DOT_INIT=1, DOT_MAC=2, DOT_ACT=3,
               RESET_MUL=4, BLEND_OLD=5, BLEND_NEW=6,
               COMMIT=7, SCORE_INIT=8, SCORE_MAC=9, SCORE_ACT=10,
               OUTPUT_HOLD=11, DROP_FRAME=12;
    reg [3:0] state;
    reg [2:0] input_index;
    reg [4:0] neuron, term;
    reg [1:0] gate;
    reg signed [15:0] features [0:7];
    reg signed [15:0] hidden [0:15];
    reg signed [15:0] hidden_next [0:15];
    reg signed [15:0] update_gate [0:15];
    reg signed [15:0] reset_gate [0:15];
    reg signed [15:0] reset_hidden [0:15];
    reg signed [15:0] candidate [0:15];
    reg signed [7:0] weights [0:1167];
    reg signed [15:0] biases [0:48];
    reg signed [39:0] accumulator;
    reg signed [15:0] operand_a, operand_b;
    wire signed [31:0] product;
    wire signed [39:0] extended_product;
    integer weight_index, bias_index;
    integer k;

    assign product = operand_a * operand_b;
    assign extended_product = {{8{product[31]}}, product};
    assign config_ready = !reset && !flush && !enable
                       && state == IDLE && input_index == 0;
    assign feature_ready = !reset && !flush && enable
                        && (state == IDLE || state == DROP_FRAME);
    assign busy = state != IDLE || input_index != 0;

    // Generated, constant lookup tables; no real-valued arithmetic in RTL.
    `include "activation_luts.vh"

    function signed [15:0] saturate_q14;
        input signed [39:0] value;
        begin
            if (value > 40'sd32767) saturate_q14 = 16'sd32767;
            else if (value < -40'sd32768) saturate_q14 = -16'sd32768;
            else saturate_q14 = value[15:0];
        end
    endfunction

    always @* begin
        operand_a = 0;
        operand_b = 0;
        weight_index = gate * 384 + neuron * 24 + term;
        bias_index = gate * 16 + neuron;
        case (state)
            DOT_MAC: begin
                if (term < 8) operand_a = features[term];
                else if (gate == 2) operand_a = reset_hidden[term - 8];
                else operand_a = hidden[term - 8];
                operand_b = {{8{weights[weight_index][7]}}, weights[weight_index]};
            end
            RESET_MUL: begin
                operand_a = reset_gate[neuron];
                operand_b = hidden[neuron];
            end
            BLEND_OLD: begin
                operand_a = update_gate[neuron];
                operand_b = hidden[neuron];
            end
            BLEND_NEW: begin
                operand_a = 16'sd16384 - update_gate[neuron];
                operand_b = candidate[neuron];
            end
            SCORE_MAC: begin
                operand_a = hidden[term];
                operand_b = {{8{weights[1152+term][7]}}, weights[1152+term]};
            end
            default: begin operand_a = 0; operand_b = 0; end
        endcase
    end

    // Weight and bias storage retains its contents through reset/flush.
    // Load every entry with enable=0 before accepting any frames.
    always @(posedge clk) begin
        if (config_ready) begin
            if (weight_write && weight_address < 1168)
                weights[weight_address] <= weight_data;
            if (bias_write && bias_address < 49)
                biases[bias_address] <= bias_data;
        end
    end

    always @(posedge clk) begin
        if (reset || flush) begin
            state <= IDLE;
            input_index <= 0;
            neuron <= 0;
            term <= 0;
            gate <= 0;
            accumulator <= 0;
            score <= 0;
            score_valid <= 0;
            frame_error <= 0;
            for (k=0; k<16; k=k+1) begin
                hidden[k] <= 0;
                hidden_next[k] <= 0;
            end
        end else begin
            frame_error <= 0;
            case (state)
                IDLE: if (feature_valid && feature_ready) begin
                    features[input_index] <= feature_data;
                    if (feature_last) begin
                        input_index <= 0;
                        if (input_index == 7) begin
                            gate <= 0; neuron <= 0; term <= 0;
                            state <= DOT_INIT;
                        end else frame_error <= 1;
                    end else if (input_index == 7) begin
                        input_index <= 0;
                        frame_error <= 1;
                        state <= DROP_FRAME;
                    end else input_index <= input_index + 1'b1;
                end
                DROP_FRAME: if (feature_valid && feature_ready && feature_last)
                    state <= IDLE;
                DOT_INIT: begin
                    accumulator <= $signed({{24{biases[bias_index][15]}},
                                            biases[bias_index]}) <<< 6;
                    term <= 0;
                    state <= DOT_MAC;
                end
                DOT_MAC: begin
                    accumulator <= accumulator + extended_product;
                    if (term == 23) state <= DOT_ACT;
                    else term <= term + 1'b1;
                end
                DOT_ACT: begin
                    if (gate == 0)
                        update_gate[neuron] <= lookup_sigmoid(accumulator >>> 6);
                    else if (gate == 1)
                        reset_gate[neuron] <= lookup_sigmoid(accumulator >>> 6);
                    else candidate[neuron] <= lookup_tanh(accumulator >>> 6);
                    if (neuron != 15) begin
                        neuron <= neuron + 1'b1; state <= DOT_INIT;
                    end else begin
                        neuron <= 0;
                        if (gate == 0) begin gate <= 1; state <= DOT_INIT; end
                        else if (gate == 1) state <= RESET_MUL;
                        else state <= BLEND_OLD;
                    end
                end
                RESET_MUL: begin
                    reset_hidden[neuron] <= saturate_q14(extended_product >>> 14);
                    if (neuron == 15) begin
                        neuron <= 0; gate <= 2; state <= DOT_INIT;
                    end else neuron <= neuron + 1'b1;
                end
                BLEND_OLD: begin
                    accumulator <= extended_product;
                    state <= BLEND_NEW;
                end
                BLEND_NEW: begin
                    hidden_next[neuron] <= saturate_q14(
                        (accumulator + extended_product) >>> 14);
                    if (neuron == 15) begin neuron <= 0; state <= COMMIT; end
                    else begin neuron <= neuron + 1'b1; state <= BLEND_OLD; end
                end
                COMMIT: begin
                    for (k=0; k<16; k=k+1) hidden[k] <= hidden_next[k];
                    state <= SCORE_INIT;
                end
                SCORE_INIT: begin
                    accumulator <= $signed({{24{biases[48][15]}},biases[48]}) <<< 6;
                    term <= 0; state <= SCORE_MAC;
                end
                SCORE_MAC: begin
                    accumulator <= accumulator + extended_product;
                    if (term == 15) state <= SCORE_ACT;
                    else term <= term + 1'b1;
                end
                SCORE_ACT: begin
                    // Q2.14 sigmoid result -> unsigned Q1.15 score.
                    score <= {lookup_sigmoid(accumulator >>> 6), 1'b0};
                    score_valid <= 1;
                    state <= OUTPUT_HOLD;
                end
                OUTPUT_HOLD: if (score_ready) begin
                    score_valid <= 0; state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
