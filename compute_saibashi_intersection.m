function res = compute_saibashi_intersection(cfg)
% COMPUTE_SAIBASHI_INTERSECTION 楕円主桁（傾き対応）・円リアスパー・菜箸の共通外接線配置と相貫曲線を計算する
%
%   res = compute_saibashi_intersection(cfg)
%
% 前提構造:
%   - 主桁       : 部分積層による楕円断面の定断面（直管）パイプ（横外径 Dx, 縦外径 Dz, 傾き tilt_deg）
%   - リアスパー : 円断面の定断面（直管）パイプ（外径 D_rear）
%   - 菜箸       : 円断面の定断面パイプ（外径 d_strut）、翼弦断面（XZ面）内で直交配置
%   - 配置条件   : 主桁（楕円）とリアスパー（円）の共通外接線（上側または下側）が
%                  菜箸の一番外側（最長端, phi = 0）に接する
%
% 入力構造体 cfg のフィールド:
%   --- 主桁（楕円） ---
%   cfg.D_main_x          : 主桁の横外径（楕円短軸/弦方向） [mm]
%   cfg.D_main_z          : 主桁の縦外径（楕円長軸/翼厚方向） [mm]
%   cfg.main_tilt_deg     : 主桁楕円の傾き角（反時計回り正） [deg]（既定 0）
%   cfg.main_pos_c        : 主桁の弦方向位置（%c/100）※ .dat由来の wing_sec 使用時
%   cfg.main_z_align      : 'mid'（既定）, 'upper', 'lower', 'chord'
%   cfg.main_z_offset     : 主桁中心のZ微調整オフセット [mm]（既定 0）
%   cfg.main_plank_t      : プランク厚逃げ量 [mm]（既定 0）
%   cfg.main_center       : [X1; Z1] 直接指定（SCR読み込み時または座標直指定時）
%
%   --- リアスパー（円） ---
%   cfg.D_rear            : リアスパーの外径 [mm]
%   cfg.rear_pos_c        : リアスパーの弦方向位置（%c/100）※ .dat由来の wing_sec 使用時
%   cfg.rear_z_align      : 'mid'（既定）, 'upper', 'lower', 'chord'
%   cfg.rear_z_offset     : リアスパー中心のZ微調整オフセット [mm]（既定 0）
%   cfg.rear_plank_t      : プランク厚逃げ量 [mm]（既定 0）
%   cfg.rear_center       : [X2; Z2] 直接指定（SCR読み込み時または座標直指定時）
%
%   --- 翼断面データ（プレビューおよび .dat 時の中心計算用） ---
%   cfg.wing_sec          : interpolate_wing_section または interpolate_scr_rib の出力構造体（省略可）
%
%   --- 菜箸 ---
%   cfg.d_strut           : 菜箸の外径 [mm]
%   cfg.t_strut           : 菜箸の肉厚 [mm]（cut_reference = 'inner' 時に使用, 既定 0）
%   cfg.cut_reference     : 'outer'（外周面基準, 既定）または 'inner'（内周面基準）
%   cfg.tangent_side      : 'top'（上側共通外接線, 既定）または 'bottom'（下側共通外接線）
%   cfg.tangent_clearance : 共通外接線から内側への追加クリアランス [mm]（ぴったりなら 0）
%   cfg.num_points        : 円周方向の分割点数（既定 361）

    % --- 既定値の補完と入力検証 ---
    t_strut       = get_def(cfg, 't_strut', 0);
    cut_reference = lower(get_def(cfg, 'cut_reference', 'outer'));
    tangent_side  = lower(get_def(cfg, 'tangent_side', 'top'));
    clearance     = get_def(cfg, 'tangent_clearance', 0);
    shift_main_in = get_def(cfg, 'shift_main_in', 0);
    shift_rear_in = get_def(cfg, 'shift_rear_in', 0);
    main_tilt_deg = get_def(cfg, 'main_tilt_deg', 0);
    N             = get_def(cfg, 'num_points', 361);

    validateattributes(cfg.D_main_x, {'numeric'}, {'scalar', 'positive'});
    validateattributes(cfg.D_main_z, {'numeric'}, {'scalar', 'positive'});
    validateattributes(cfg.D_rear,   {'numeric'}, {'scalar', 'positive'});
    validateattributes(cfg.d_strut,  {'numeric'}, {'scalar', 'positive'});
    validateattributes(t_strut,      {'numeric'}, {'scalar', 'nonnegative'});

    a1    = cfg.D_main_x / 2; % 主桁楕円: 横半軸
    b1    = cfg.D_main_z / 2; % 主桁楕円: 縦半軸
    R2    = cfg.D_rear   / 2; % リアスパー円: 半径
    r_out = cfg.d_strut  / 2; % 菜箸外半径

    switch cut_reference
        case 'outer'
            r_calc = r_out;
        case 'inner'
            r_calc = r_out - t_strut;
            if r_calc <= 0
                error('compute_saibashi_intersection:InvalidThickness', ...
                    '肉厚 t_strut が菜箸外径の半分以上になっています。');
            end
        otherwise
            error('compute_saibashi_intersection:InvalidRef', ...
                'cut_reference は ''outer'' または ''inner'' を指定してください。');
    end

    % --- 主桁中心 C1 = [X1; Z1]、リアスパー中心 C2 = [X2; Z2] の決定 ---
    warnings_list = {};
    sec = get_def(cfg, 'wing_sec', []);
    has_direct_centers = isfield(cfg, 'main_center') && ~isempty(cfg.main_center) && ...
                         isfield(cfg, 'rear_center') && ~isempty(cfg.rear_center);

    if has_direct_centers
        C1 = cfg.main_center(:);
        C2 = cfg.rear_center(:);
    elseif ~isempty(sec) && isfield(sec, 'x_norm')
        [C1, warn1] = place_spar_in_airfoil(sec, cfg.main_pos_c, b1, ...
            get_def(cfg, 'main_z_align', 'mid'), ...
            get_def(cfg, 'main_z_offset', 0), ...
            get_def(cfg, 'main_plank_t', 0), '主桁');
        [C2, warn2] = place_spar_in_airfoil(sec, cfg.rear_pos_c, R2, ...
            get_def(cfg, 'rear_z_align', 'mid'), ...
            get_def(cfg, 'rear_z_offset', 0), ...
            get_def(cfg, 'rear_plank_t', 0), 'リアスパー');
        if ~isempty(warn1), warnings_list{end+1} = warn1; end
        if ~isempty(warn2), warnings_list{end+1} = warn2; end
    else
        error('compute_saibashi_intersection:MissingCenters', ...
            'main_center / rear_center、または .dat 由来の wing_sec を指定してください。');
    end

    if C2(1) <= C1(1)
        error('compute_saibashi_intersection:InvalidOrder', ...
            'リアスパーは主桁より後方（X2 > X1）に配置してください。');
    end

    % --- 傾き楕円（主桁）と円（リアスパー）の共通外接線を厳密解法で求める ---
    [n_tan, T1, T2] = solve_tilted_ellipse_circle_common_tangent( ...
        C1, a1, b1, main_tilt_deg, C2, R2, tangent_side);

    t_tan_raw = T2 - T1;
    L_tan     = norm(t_tan_raw);
    t_tan     = t_tan_raw / L_tan;

    % --- 傾き調整（shift_main_in, shift_rear_in）を反映した菜箸の外側母線と中心軸 ---
    % 外側母線は、共通外接線接点 T1, T2 からそれぞれ内側 (-n_tan) へ
    % (clearance + shift_main_in), (clearance + shift_rear_in) シフトした2点を結ぶ直線
    P1_out = T1 - (clearance + shift_main_in) * n_tan;
    P2_out = T2 - (clearance + shift_rear_in) * n_tan;
    t_raw  = P2_out - P1_out;
    L_axis = norm(t_raw);
    if L_axis <= 1e-6
        error('compute_saibashi_intersection:DegenerateAxis', '菜箸軸長が0になっています。');
    end
    t_xz = t_raw / L_axis;

    % 新しい外側母線の外向き単位法線 n_xz（t_xz に直交し、元の n_tan と同向き）
    n_cand = [-t_xz(2); t_xz(1)];
    if dot(n_cand, n_tan) < 0
        n_cand = -n_cand;
    end
    n_xz = n_cand / norm(n_cand);

    % 元の共通外接線からの傾き変化角 [deg]（反時計回り正）
    delta_angle_deg = atan2d(t_tan(1)*t_xz(2) - t_tan(2)*t_xz(1), dot(t_tan, t_xz));

    % 菜箸の中心軸（外側母線から内側 -n_xz へ r_out だけ平行移動）
    Q1_xz = P1_out - r_out * n_xz;
    Q2_xz = P2_out - r_out * n_xz;

    % --- 円周角 phi in [-pi, pi]（phi = 0 が共通外接線側 = 一番外側・最長端） ---
    phi = linspace(-pi, pi, N);

    % 主桁（傾き楕円柱）との相貫曲線: +w 側へ出る交点 ('max')
    [w_main, miss_main] = intersect_tilted_ellipse_cylinder( ...
        Q1_xz, n_xz, t_xz, r_calc, phi, C1, a1, b1, main_tilt_deg, 'max');

    % リアスパー（円柱）との相貫曲線: +w 方向に進んで最初に当たる交点 ('min')
    [w_rear, miss_rear] = intersect_tilted_ellipse_cylinder( ...
        Q1_xz, n_xz, t_xz, r_calc, phi, C2, R2, R2, 0.0, 'min');

    % --- 成立性・干渉チェック ---
    if any(miss_main)
        warnings_list{end+1} = sprintf( ...
            '主桁側で菜箸の一部（%.1f%%）が主桁楕円外周からはみ出しています。径を確認してください。', ...
            100 * mean(miss_main));
    end
    if any(miss_rear)
        warnings_list{end+1} = sprintf( ...
            'リアスパー側で菜箸の一部（%.1f%%）がリアスパー外径からはみ出しています。リアスパー径と菜箸径を確認してください。', ...
            100 * mean(miss_rear));
    end
    if any(w_rear <= w_main)
        warnings_list{end+1} = '主桁とリアスパーが近すぎて菜箸の両端カットラインが交差しています。';
    end

    % --- 3D座標（X:弦方向, Y:スパン方向, Z:上下方向） ---
    e_w = [t_xz(1); 0; t_xz(2)];
    e_u = [n_xz(1); 0; n_xz(2)];
    e_v = cross(e_u, e_w);
    e_v = e_v / norm(e_v);

    Q1_3d = [Q1_xz(1); 0; Q1_xz(2)];
    Q2_3d = [Q2_xz(1); 0; Q2_xz(2)];

    X_main_3d = zeros(3, N);
    X_rear_3d = zeros(3, N);
    for i = 1:N
        radial = r_calc * (cos(phi(i)) * e_u + sin(phi(i)) * e_v);
        X_main_3d(:, i) = Q1_3d + radial + w_main(i) * e_w;
        X_rear_3d(:, i) = Q1_3d + radial + w_rear(i) * e_w;
    end

    % --- 展開図寸法と主要指標 ---
    circumference = pi * cfg.d_strut;
    y_circ        = r_out * phi;

    w_main_min = min(w_main);
    w_main_max = max(w_main);
    w_rear_min = min(w_rear);
    w_rear_max = max(w_rear);

    w_main_ref = interp1(phi, w_main, 0, 'linear');
    w_rear_ref = interp1(phi, w_rear, 0, 'linear');

    L_total_max = w_rear_max - w_main_min;
    L_total_min = w_rear_min - w_main_max;
    L_ref       = w_rear_ref - w_main_ref;
    depth_main  = w_main_max - w_main_min;
    depth_rear  = w_rear_max - w_rear_min;

    % --- 出力構造体 ---
    res = struct();
    res.cfg           = cfg;
    res.wing_sec      = sec;
    res.ref_label     = 'OUTER (TANGENT)';
    res.tangent_side  = tangent_side;
    res.cut_reference = cut_reference;
    res.t_strut       = t_strut;

    res.main          = struct('C', C1, 'a', a1, 'b', b1, ...
                               'Dx', cfg.D_main_x, 'Dz', cfg.D_main_z, ...
                               'tilt_deg', main_tilt_deg);
    res.rear          = struct('C', C2, 'R', R2, 'D', cfg.D_rear);
    res.tangent       = struct('n', n_tan, 't', t_tan, 'T1', T1, 'T2', T2, ...
                               'L_tan', L_tan, 'slope_deg', atan2d(t_xz(2), t_xz(1)), ...
                               'tan_slope_deg', atan2d(t_tan(2), t_tan(1)));
    res.tilt_adjust   = struct('shift_main', shift_main_in, ...
                               'shift_rear', shift_rear_in, ...
                               'delta_angle_deg', delta_angle_deg, ...
                               'was_adjusted', (abs(shift_main_in) > 1e-6 || abs(shift_rear_in) > 1e-6));
    res.frame         = struct('Q1', Q1_3d, 'Q2', Q2_3d, 'e_u', e_u, 'e_v', e_v, 'e_w', e_w);

    res.phi           = phi;
    res.phi_deg       = rad2deg(phi);
    res.y_circ        = y_circ;
    res.circumference = circumference;
    res.r_out         = r_out;
    res.r_calc        = r_calc;

    res.w_main        = w_main;
    res.w_rear        = w_rear;
    res.miss_main     = miss_main;
    res.miss_rear     = miss_rear;
    res.X_main_3d     = X_main_3d;
    res.X_rear_3d     = X_rear_3d;

    res.L_tan         = L_tan;
    res.L_total_max   = L_total_max;
    res.L_total_min   = L_total_min;
    res.L_ref         = L_ref;
    res.depth_main    = depth_main;
    res.depth_rear    = depth_rear;
    res.w_main_min    = w_main_min;
    res.w_main_max    = w_main_max;
    res.w_rear_min    = w_rear_min;
    res.w_rear_max    = w_rear_max;
    res.w_main_ref    = w_main_ref;
    res.w_rear_ref    = w_rear_ref;
    res.warnings      = warnings_list;
end

%% ===== ローカル関数: 翼型断面内での桁中心座標の決定 =====
function [C, warn_msg] = place_spar_in_airfoil(sec, pos_c, half_h, align_mode, z_off, plank_t, label)
    warn_msg = '';
    X = pos_c * sec.chord;
    Z_u = interp1(sec.x_norm, sec.Z_upper, pos_c, 'pchip');
    Z_l = interp1(sec.x_norm, sec.Z_lower, pos_c, 'pchip');

    switch lower(align_mode)
        case 'mid'
            Z = 0.5 * (Z_u + Z_l) + z_off;
        case 'upper'
            Z = Z_u - plank_t - half_h + z_off;
        case 'lower'
            Z = Z_l + plank_t + half_h + z_off;
        case 'chord'
            Z = z_off;
        otherwise
            error('compute_saibashi_intersection:InvalidAlign', ...
                'z_align は ''mid'', ''upper'', ''lower'', ''chord'' のいずれかを指定してください。');
    end

    if (Z + half_h) > Z_u + 1e-6 || (Z - half_h) < Z_l - 1e-6
        warn_msg = sprintf('%s(%.1f%%c)の縦外径 %.1f mm が翼厚 %.1f mm から一部はみ出しています。', ...
            label, 100*pos_c, 2*half_h, Z_u - Z_l);
    end
    C = [X; Z];
end

%% ===== ローカル関数: 傾き楕円(C1, a1, b1, tilt_deg)と円(C2, R2)の共通外接線 =====
function [n_xz, T1, T2] = solve_tilted_ellipse_circle_common_tangent(C1, a1, b1, tilt_deg, C2, R2, side)
    d     = C2 - C1;
    dx    = d(1);
    dz    = d(2);
    alpha = atan2(dz, dx);
    phi0  = deg2rad(tilt_deg);

    % 支持関数方程式: d . n(th) - (h_ellipse(th - phi0) - R2) = 0
    f = @(th) dx*cos(th) + dz*sin(th) - sqrt((a1*cos(th - phi0)).^2 + (b1*sin(th - phi0)).^2) + R2;

    if f(alpha) <= 0 || f(alpha + pi) >= 0
        error('compute_saibashi_intersection:NoCommonTangent', ...
            '主桁（楕円）とリアスパー（円）が重なっているため、共通外接線が存在しません。');
    end

    opts = optimset('TolX', 1e-14);
    switch side
        case 'top'
            th_star = fzero(f, [alpha, alpha + pi], opts);
        case 'bottom'
            th_star = fzero(f, [alpha - pi, alpha], opts);
        otherwise
            error('compute_saibashi_intersection:InvalidSide', ...
                'tangent_side は ''top'' または ''bottom'' を指定してください。');
    end

    n_xz = [cos(th_star); sin(th_star)];

    % 楕円ローカル座標での接点を世界座標へ回転戻し
    ca = cos(phi0); sa = sin(phi0);
    R_rot  = [ca, -sa; sa, ca];
    n_loc  = R_rot.' * n_xz;
    h1     = sqrt((a1 * n_loc(1))^2 + (b1 * n_loc(2))^2);
    T1_loc = [(a1^2 * n_loc(1)) / h1; (b1^2 * n_loc(2)) / h1];

    T1 = C1 + R_rot * T1_loc;
    T2 = C2 + R2 * n_xz;
end

%% ===== ローカル関数: 菜箸母線と傾き楕円柱（円柱含む）の厳密交点 =====
function [w_sol, is_miss] = intersect_tilted_ellipse_cylinder( ...
        Q1, n_xz, t_xz, r_calc, phi, C_ctr, a, b, tilt_deg, branch)

    N = numel(phi);
    w_sol   = zeros(1, N);
    is_miss = false(1, N);

    % 楕円ローカル座標へ変換
    ca = cosd(tilt_deg); sa = sind(tilt_deg);
    Rt = [ca, sa; -sa, ca]; % R_rot'
    q_loc = Rt * (Q1 - C_ctr);
    n_loc = Rt * n_xz;
    t_loc = Rt * t_xz;

    inv_a2 = 1 / (a^2);
    inv_b2 = 1 / (b^2);

    A = t_loc(1)^2 * inv_a2 + t_loc(2)^2 * inv_b2;
    disc_tol = 1e-10 * A;

    for i = 1:N
        cphi = cos(phi(i));
        dx0  = q_loc(1) + r_calc * cphi * n_loc(1);
        dz0  = q_loc(2) + r_calc * cphi * n_loc(2);

        B = 2 * (dx0 * t_loc(1) * inv_a2 + dz0 * t_loc(2) * inv_b2);
        C = dx0^2 * inv_a2 + dz0^2 * inv_b2 - 1;
        D = B^2 - 4 * A * C;

        if D >= -disc_tol
            sqrtD = sqrt(max(0, D));
            if strcmp(branch, 'max')
                w_sol(i) = (-B + sqrtD) / (2 * A);
            else
                w_sol(i) = (-B - sqrtD) / (2 * A);
            end
        else
            is_miss(i) = true;
            w_sol(i)   = -B / (2 * A);
        end
    end
end

%% ===== 補助関数 =====
function val = get_def(s, name, default_val)
    if isfield(s, name) && ~isempty(s.(name))
        val = s.(name);
    else
        val = default_val;
    end
end
