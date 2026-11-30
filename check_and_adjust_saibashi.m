function [res_list_out, chk] = check_and_adjust_saibashi(cfg_list, opts)
% CHECK_AND_ADJUST_SAIBASHI 翼型飛び出しチェック・傾き自動調整・リアスパー側干渉の双方削りを行う
%
%   [res_list_out, chk] = check_and_adjust_saibashi(cfg_list, opts)
%
% 入力:
%   cfg_list : 同一スパン位置の菜箸設定 cfg のセル配列（1本、または {cfg_top, cfg_bottom} の2本）
%   opts     : オプション構造体（省略可）
%     .auto_adjust             : true（飛び出し時に傾きを自動調整, 既定） / false
%     .miter_rear_interference : true（リアスパー側で菜箸同士が干渉したら双方を削る, 既定） / false
%     .miter_gap_mm            : 双方削り時の突き合わせ隙間 [mm]（ピタッと当てるなら 0.0, 既定 0.0）
%     .skin_margin_mm          : 翼型内壁からの必要余裕 [mm]（既定 0.0）
%     .min_strut_gap_mm        : miter_rear_interference=false 時の上下菜箸最小確保隙間 [mm]（既定 1.0）
%
% 出力:
%   res_list_out : 各菜箸の結果セル配列（傾き調整＋リアスパー双方削り反映済み）
%   chk          : チェック＆調整サマリー構造体

    if nargin < 2 || isempty(opts)
        opts = struct();
    end
    auto_adjust      = get_opt(opts, 'auto_adjust',             true);
    miter_enable     = get_opt(opts, 'miter_rear_interference', true);
    miter_gap_mm     = get_opt(opts, 'miter_gap_mm',            0.0);
    skin_margin_mm   = get_opt(opts, 'skin_margin_mm',          0.0);
    min_strut_gap_mm = get_opt(opts, 'min_strut_gap_mm',        1.0);

    n_struts = numel(cfg_list);
    res_orig = cell(1, n_struts);
    for k = 1:n_struts
        c = cfg_list{k};
        c.shift_main_in = 0;
        c.shift_rear_in = 0;
        res_orig{k} = compute_saibashi_intersection(c);
    end

    wing_sec    = res_orig{1}.wing_sec;
    has_airfoil = ~isempty(wing_sec) && (isfield(wing_sec, 'outline_X') || isfield(wing_sec, 'X'));

    % --- 調整前の飛び出し量＆菜箸間隙間を評価 ---
    eval_orig   = evaluate_assembly(res_orig, wing_sec, skin_margin_mm);
    need_adjust = auto_adjust && has_airfoil && any([eval_orig.protrusions] > 1e-4);

    if need_adjust
        res_adj = optimize_assembly_tilt(cfg_list, res_orig, eval_orig, ...
                                         wing_sec, skin_margin_mm, min_strut_gap_mm, ...
                                         miter_enable, miter_gap_mm);
    else
        res_adj = res_orig;
    end

    % --- リアスパー側の菜箸同士の干渉をチェックし、双方を削って干渉をなくす ---
    miter_info = struct('applied', false, 'trim_top_mm', 0, 'trim_bot_mm', 0, ...
                        'gap_mm', miter_gap_mm, 'O_int', [NaN; NaN], 'm_vec', [NaN; NaN], ...
                        'u_mid', [NaN; NaN], 'invalid_cut', false);
    res_final = res_adj;
    if n_struts >= 2
        idx_top = find(cellfun(@(r) strcmpi(r.tangent_side, 'top'),    res_final), 1);
        idx_bot = find(cellfun(@(r) strcmpi(r.tangent_side, 'bottom'), res_final), 1);
        if ~isempty(idx_top) && ~isempty(idx_bot)
            if miter_enable
                [r_t, r_b, miter_info] = apply_rear_miter_cut( ...
                    res_final{idx_top}, res_final{idx_bot}, miter_gap_mm);
                res_final{idx_top} = r_t;
                res_final{idx_bot} = r_b;
            else
                empty_m = struct('applied', false, 'trim_mm', 0, 'gap_mm', 0, ...
                                 'O_int', [NaN; NaN], 'm_vec', [NaN; NaN], 'u_mid', [NaN; NaN]);
                res_final{idx_top}.miter_cut = empty_m;
                res_final{idx_bot}.miter_cut = empty_m;
            end
        end
    else
        empty_m = struct('applied', false, 'trim_mm', 0, 'gap_mm', 0, ...
                         'O_int', [NaN; NaN], 'm_vec', [NaN; NaN], 'u_mid', [NaN; NaN]);
        res_final{1}.miter_cut = empty_m;
    end

    % 双方削り後の最終評価（削り後は干渉ゼロになっていることを確認）
    eval_final = evaluate_assembly(res_final, wing_sec, skin_margin_mm);

    % --- 出力チェック構造体の構築 ---
    chk = struct();
    chk.strut_gap_mm       = eval_final.strut_gap_mm;
    chk.strut_gap_pt       = eval_final.strut_gap_pt;
    chk.miter_info         = miter_info;
    chk.is_strut_collision = ~miter_enable && ~isnan(eval_final.strut_gap_mm) && ...
                             (eval_final.strut_gap_mm < min_strut_gap_mm - 1e-3);
    chk.warnings           = {};

    items_chk = repmat(struct(), 1, n_struts);
    for k = 1:n_struts
        r = res_final{k};
        orig_p    = eval_orig.protrusions(k);
        final_p   = eval_final.protrusions(k);
        was_adj   = r.tilt_adjust.was_adjusted;
        was_miter = isfield(r, 'miter_cut') && r.miter_cut.applied;
        is_out    = has_airfoil && (final_p > 1e-3);

        if ~has_airfoil
            st_txt = 'N/A';
        elseif ~is_out && ~was_adj && ~was_miter
            st_txt = 'OK';
        elseif ~is_out && was_adj && was_miter
            st_txt = sprintf('調整+削り(%.1fmm)', r.miter_cut.trim_mm);
        elseif ~is_out && was_adj
            st_txt = sprintf('調整済(%+.2f°)', r.tilt_adjust.delta_angle_deg);
        elseif ~is_out && was_miter
            st_txt = sprintf('双方削り(%.1fmm)', r.miter_cut.trim_mm);
        else
            if chk.is_strut_collision || (n_struts == 2 && ~miter_enable && eval_final.strut_gap_mm <= min_strut_gap_mm + 0.2)
                st_txt = sprintf('限界残 %.2fmm', final_p);
            else
                st_txt = sprintf('はみ出し %.2fmm', final_p);
            end
        end

        items_chk(k).side             = r.tangent_side;
        items_chk(k).orig_protrusion  = orig_p;
        items_chk(k).final_protrusion = final_p;
        items_chk(k).min_clearance    = -final_p;
        items_chk(k).worst_pt         = eval_final.worst_pts(:, k);
        items_chk(k).is_outside       = is_out;
        items_chk(k).was_adjusted     = was_adj;
        items_chk(k).was_mitered      = was_miter;
        items_chk(k).miter_trim_mm    = r.miter_cut.trim_mm;
        items_chk(k).delta_angle_deg  = r.tilt_adjust.delta_angle_deg;
        items_chk(k).shift_main       = r.tilt_adjust.shift_main;
        items_chk(k).shift_rear       = r.tilt_adjust.shift_rear;
        items_chk(k).status_text      = st_txt;

        r.airfoil_check = items_chk(k);
        r.strut_gap_mm  = eval_final.strut_gap_mm;
        res_final{k}    = r;

        if is_out
            if auto_adjust
                chk.warnings{end+1} = sprintf( ...
                    '[%s] 制約限界により翼型から %.2f mm の飛び出しが残りました（調整角 %+.2f°）。', ...
                    upper(r.tangent_side), final_p, r.tilt_adjust.delta_angle_deg);
            else
                chk.warnings{end+1} = sprintf( ...
                    '[%s] 翼型から最大 %.2f mm 飛び出しています (X=%.1f mm)。傾き自動調整をONにしてください。', ...
                    upper(r.tangent_side), final_p, eval_final.worst_pts(1, k));
            end
        elseif was_adj
            chk.warnings{end+1} = sprintf( ...
                '[%s] 翼型はみ出し(%.2f mm)を検出したため、傾きを %+.2f° 自動調整しました (余裕 %.2f mm)。', ...
                upper(r.tangent_side), orig_p, r.tilt_adjust.delta_angle_deg, -final_p);
        end
    end

    if miter_info.applied
        chk.warnings{end+1} = sprintf( ...
            'リアスパー側の上下菜箸干渉を検出したため、双方を二等分面で削りました (TOP最大 %.2f mm / BOT最大 %.2f mm 削り, 突き合わせ隙間 %.2f mm)。', ...
            miter_info.trim_top_mm, miter_info.trim_bot_mm, miter_info.gap_mm);
    elseif chk.is_strut_collision
        chk.warnings{end+1} = sprintf( ...
            '上下の菜箸同士が最接近 %.2f mm（目標 %.2f mm 未満）です (X=%.1f mm)。リアスパー干渉削りをONにするか菜箸径を見直してください。', ...
            eval_final.strut_gap_mm, min_strut_gap_mm, eval_final.strut_gap_pt(1));
    end

    chk.items    = items_chk;
    res_list_out = res_final;
end

%% ===== 傾き自動最適化ソルバー（非接触制約 / リア双方削り両対応） =====
function res_best = optimize_assembly_tilt(cfg_list, res_orig, eval_orig, ...
                                           wing_sec, skin_margin_mm, min_strut_gap_mm, ...
                                           miter_enable, miter_gap_mm)
    n_struts    = numel(cfg_list);
    adj_mask    = (eval_orig.protrusions > 1e-4);
    adj_indices = find(adj_mask);
    n_adj       = numel(adj_indices);

    r0     = res_orig{1};
    h1_max = max(0.5, 2 * r0.main.b - r0.cfg.d_strut - 1.0);
    h2_max = max(0.5, 2 * r0.rear.R - r0.cfg.d_strut - 0.5);
    if h2_max < 0.5
        h2_max = max(0.5, r0.rear.R);
    end

    % 非接触制約（miter_enable = false のとき厳守）
    if ~miter_enable && n_struts == 2 && ~isnan(eval_orig.strut_gap_mm)
        if eval_orig.strut_gap_mm >= min_strut_gap_mm
            req_gap = min_strut_gap_mm;
        else
            req_gap = eval_orig.strut_gap_mm;
        end
    else
        req_gap = -inf;
    end

    idx_top = find(cellfun(@(r) strcmpi(r.tangent_side, 'top'),    res_orig), 1);
    idx_bot = find(cellfun(@(r) strcmpi(r.tangent_side, 'bottom'), res_orig), 1);

    function [cost, res_try] = eval_x(x_vec)
        res_try   = res_orig;
        pen       = 0;
        shift_reg = 0;

        for idx_j = 1:n_adj
            k_s = adj_indices(idx_j);
            h1  = x_vec(2*idx_j - 1);
            h2  = x_vec(2*idx_j);

            if h1 < 0, pen = pen + 1e5 * (-h1 + (-h1)^2); h1 = 0; end
            if h2 < 0, pen = pen + 1e5 * (-h2 + (-h2)^2); h2 = 0; end
            if h1 > h1_max, pen = pen + 1e4 * (h1 - h1_max)^2; h1 = h1_max; end
            if h2 > h2_max, pen = pen + 1e4 * (h2 - h2_max)^2; h2 = h2_max; end

            c_try = cfg_list{k_s};
            c_try.shift_main_in = h1;
            c_try.shift_rear_in = h2;
            c_try.num_points    = 73;

            try
                r_try = compute_saibashi_intersection(c_try);
            catch
                cost = 1e9;
                return;
            end

            if any(r_try.miss_main) || any(r_try.miss_rear) || any(r_try.w_rear <= r_try.w_main)
                pen = pen + 5e4 * (mean(r_try.miss_main) + mean(r_try.miss_rear) + 0.5);
            end

            res_try{k_s} = r_try;
            shift_reg = shift_reg + 0.01 * (h1^2 + 1.5 * h2^2) + 0.02 * (h1 + h2);
        end

        ev = evaluate_assembly(res_try, wing_sec, skin_margin_mm);

        % 1. 翼型からの飛び出しペナルティ（最優先）
        protr_sum = sum(max(0, ev.protrusions));
        protr_pen = 2000.0 * protr_sum + 8000.0 * sum(max(0, ev.protrusions).^2);

        % 2. 菜箸間制約
        gap_pen = 0;
        if n_struts == 2 && ~isempty(idx_top) && ~isempty(idx_bot)
            if ~miter_enable
                % 削りOFF: 菜箸同士が接触しないよう厳守
                if ~isnan(ev.strut_gap_mm) && ev.strut_gap_mm < req_gap
                    viol = req_gap - ev.strut_gap_mm;
                    gap_pen = 1e5 * (viol + 10 * viol^2);
                end
            else
                % 削りON: リアスパー側干渉は双方削りで許容するが、
                % 削りすぎて外側接着面(phi=0)まで消えたり主桁側で交差するのを禁止
                [rt_m, rb_m, mi] = apply_rear_miter_cut(res_try{idx_top}, res_try{idx_bot}, miter_gap_mm);
                if mi.invalid_cut
                    gap_pen = gap_pen + 1e5;
                end
                % 外側母線(phi=0)は必ずリアスパーに接着していることを維持
                if rt_m.w_rear_ref < res_try{idx_top}.w_rear_ref - 1e-3 || ...
                   rb_m.w_rear_ref < res_try{idx_bot}.w_rear_ref - 1e-3
                    gap_pen = gap_pen + 5e4;
                end
            end
        end

        cost = pen + gap_pen + protr_pen + shift_reg;
    end

    best_x    = zeros(1, 2*n_adj);
    best_cost = eval_x(best_x);

    p_max_vec = eval_orig.protrusions(adj_indices);
    if n_adj == 1
        p0 = max(0.5, p_max_vec(1));
        cand_h1 = unique([0, p0*0.5, p0*1.1, p0*1.6, min(h1_max, p0*2.5)]);
        cand_h2 = unique([0, p0*0.5, p0*1.1, p0*1.6, min(h2_max, p0*2.5)]);
        for a_i = 1:numel(cand_h1)
            for b_i = 1:numel(cand_h2)
                xc = [min(h1_max, cand_h1(a_i)), min(h2_max, cand_h2(b_i))];
                cc = eval_x(xc);
                if cc < best_cost
                    best_cost = cc;
                    best_x    = xc;
                end
            end
        end
    else
        pA = max(0.5, p_max_vec(1));
        pB = max(0.5, p_max_vec(2));
        cands = [ ...
            0, 0, 0, 0; ...
            pA*1.2, 0, pB*1.2, 0; ...
            0, pA*1.2, 0, pB*1.2; ...
            pA*1.1, pA*1.1, pB*1.1, pB*1.1; ...
            pA*1.5, 0, 0, pB*1.5; ...
            0, pA*1.5, pB*1.5, 0 ...
        ];
        for r_i = 1:size(cands, 1)
            xc = cands(r_i, :);
            xc(1:2:end) = min(h1_max, xc(1:2:end));
            xc(2:2:end) = min(h2_max, xc(2:2:end));
            cc = eval_x(xc);
            if cc < best_cost
                best_cost = cc;
                best_x    = xc;
            end
        end
    end

    fopt = optimset('MaxIter', 250, 'MaxFunEvals', 500, 'TolX', 1e-3, 'TolFun', 1e-4, 'Display', 'off');
    [x_opt, c_opt] = fminsearch(@(xv) eval_x(xv), best_x, fopt);
    if c_opt < best_cost
        best_x = x_opt;
    end

    res_best = res_orig;
    for idx_fin = 1:n_adj
        k_s = adj_indices(idx_fin);
        h1 = min(h1_max, max(0, best_x(2*idx_fin - 1)));
        h2 = min(h2_max, max(0, best_x(2*idx_fin)));
        if h1 < 1e-3, h1 = 0; end
        if h2 < 1e-3, h2 = 0; end
        c_fin = cfg_list{k_s};
        c_fin.shift_main_in = h1;
        c_fin.shift_rear_in = h2;
        res_best{k_s} = compute_saibashi_intersection(c_fin);
    end
end

%% ===== アセンブリ評価（翼型飛び出し量 + 上下菜箸間の最小隙間） =====
function ev = evaluate_assembly(res_list, wing_sec, skin_margin_mm)
    n = numel(res_list);
    protrusions = zeros(1, n);
    worst_pts   = nan(2, n);

    has_airfoil = ~isempty(wing_sec) && (isfield(wing_sec, 'outline_X') || isfield(wing_sec, 'X'));
    n_sample = 160;

    for k = 1:n
        r = res_list{k};
        if ~has_airfoil
            continue;
        end
        f = r.frame;

        w_lo = r.w_main_ref;
        w_hi = r.w_rear_ref;
        if w_hi <= w_lo
            protrusions(k) = 0;
            continue;
        end
        wv = linspace(w_lo, w_hi, n_sample);
        p0 = [f.Q1(1); f.Q1(3)] + r.r_out * [f.e_u(1); f.e_u(3)];
        tv = [f.e_w(1); f.e_w(3)];
        Xs = p0(1) + wv * tv(1);
        Zs = p0(2) + wv * tv(2);

        z_ref_mid = linspace(r.main.C(2), r.rear.C(2), n_sample);
        [z_up, z_lo] = query_airfoil_bounds(wing_sec, Xs, z_ref_mid);

        if strcmpi(r.tangent_side, 'top')
            valid = ~isnan(z_up);
            if any(valid)
                deltas = Zs(valid) - (z_up(valid) - skin_margin_mm);
                [max_d, idx_m] = max(deltas);
                xv = Xs(valid); zv = Zs(valid);
                protrusions(k)  = max_d;
                worst_pts(:, k) = [xv(idx_m); zv(idx_m)];
            end
        else
            valid = ~isnan(z_lo);
            if any(valid)
                deltas = (z_lo(valid) + skin_margin_mm) - Zs(valid);
                [max_d, idx_m] = max(deltas);
                xv = Xs(valid); zv = Zs(valid);
                protrusions(k)  = max_d;
                worst_pts(:, k) = [xv(idx_m); zv(idx_m)];
            end
        end
    end

    strut_gap_mm = NaN;
    strut_gap_pt = [NaN; NaN];

    if n >= 2
        idx_top = find(cellfun(@(r) strcmpi(r.tangent_side, 'top'),    res_list), 1);
        idx_bot = find(cellfun(@(r) strcmpi(r.tangent_side, 'bottom'), res_list), 1);
        if ~isempty(idx_top) && ~isempty(idx_bot)
            [strut_gap_mm, strut_gap_pt] = compute_strut_pair_min_gap(res_list{idx_top}, res_list{idx_bot});
        end
    end

    ev = struct();
    ev.protrusions  = protrusions;
    ev.worst_pts    = worst_pts;
    ev.strut_gap_mm = strut_gap_mm;
    ev.strut_gap_pt = strut_gap_pt;
end

%% ===== 上下菜箸間の最小隙間（削り込み後の内側母線セグメント間で評価） =====
function [min_gap, gap_pt] = compute_strut_pair_min_gap(r_top, r_bot)
    [A1, A2] = get_inner_edge_segment(r_top);
    [B1, B2] = get_inner_edge_segment(r_bot);

    x_lo = max(min(A1(1), A2(1)), min(B1(1), B2(1)));
    x_hi = min(max(A1(1), A2(1)), max(B1(1), B2(1)));

    if x_hi <= x_lo
        min_gap = inf;
        gap_pt  = [NaN; NaN];
        return;
    end

    xs_chk = [x_lo, x_hi];
    zA = interp1([A1(1), A2(1)], [A1(2), A2(2)], xs_chk, 'linear');
    zB = interp1([B1(1), B2(1)], [B1(2), B2(2)], xs_chk, 'linear');

    dz = zA - zB;
    ang_A = atan2(A2(2) - A1(2), A2(1) - A1(1));
    ang_B = atan2(B2(2) - B1(2), B2(1) - B1(1));
    cos_avg = cos(0.5 * (ang_A + ang_B));
    signed_dist = dz * cos_avg;

    [min_gap, idx_m] = min(signed_dist);
    gap_pt = [xs_chk(idx_m); 0.5 * (zA(idx_m) + zB(idx_m))];
end

function [P1, P2] = get_inner_edge_segment(r)
    f = r.frame;
    w1 = interp1(r.phi, r.w_main, pi, 'linear');
    w2 = interp1(r.phi, r.w_rear, pi, 'linear');
    p_base = [f.Q1(1); f.Q1(3)] - r.r_out * [f.e_u(1); f.e_u(3)];
    tv     = [f.e_w(1); f.e_w(3)];
    P1 = p_base + w1 * tv;
    P2 = p_base + w2 * tv;
end

%% ===== 翼型上下面境界の厳密取得 =====
function [z_up, z_lo] = query_airfoil_bounds(sec, xq, z_mid_ref)
    n = numel(xq);
    z_up = nan(1, n);
    z_lo = nan(1, n);

    if isfield(sec, 'outline_X') && isfield(sec, 'outline_Z')
        px = sec.outline_X(:);
        pz = sec.outline_Z(:);
        if norm([px(1) - px(end), pz(1) - pz(end)]) > 1e-6
            px(end+1) = px(1);
            pz(end+1) = pz(1);
        end
        x1 = px(1:end-1); x2 = px(2:end);
        z1 = pz(1:end-1); z2 = pz(2:end);
        xmin_e = min(x1, x2);
        xmax_e = max(x1, x2);
        dx_e   = x2 - x1;

        for i = 1:n
            x = xq(i);
            hit = (x >= xmin_e) & (x <= xmax_e) & (abs(dx_e) > 1e-10);
            if ~any(hit)
                continue;
            end
            t_hit = (x - x1(hit)) ./ dx_e(hit);
            z_hit = z1(hit) + t_hit .* (z2(hit) - z1(hit));

            zm = z_mid_ref(i);
            up_hits = z_hit(z_hit >= zm);
            lo_hits = z_hit(z_hit <= zm);
            if ~isempty(up_hits), z_up(i) = min(up_hits); end
            if ~isempty(lo_hits), z_lo(i) = max(lo_hits); end
        end
    elseif isfield(sec, 'X') && isfield(sec, 'Z_upper')
        z_up = interp1(sec.X, sec.Z_upper, xq, 'pchip', NaN);
        z_lo = interp1(sec.X, sec.Z_lower, xq, 'pchip', NaN);
    end
end

%% ===== 補助関数 =====
function val = get_opt(s, name, default_val)
    if isfield(s, name) && ~isempty(s.(name))
        val = s.(name);
    else
        val = default_val;
    end
end
