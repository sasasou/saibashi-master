function fig = plot_saibashi_3d(res_or_pair, show_figure, title_str)
% PLOT_SAIBASHI_3D 翼型断面＋楕円主桁＋円リアスパー＋共通外接線＋菜箸を2D断面/3Dで可視化する
%
%   fig = plot_saibashi_3d(res)
%   fig = plot_saibashi_3d({res_top, res_bot}, show_figure, title_str)
%
% 入力:
%   res_or_pair : compute_saibashi_intersection の結果構造体（単体または上下ペアのセル配列）
%   show_figure : true（表示, 既定）または false（非表示で画像保存等に使用）
%   title_str   : 図のタイトル文字列（省略可）

    if nargin < 2 || isempty(show_figure)
        show_figure = true;
    end
    if nargin < 3
        title_str = '';
    end

    if iscell(res_or_pair)
        res_list = res_or_pair;
    else
        res_list = {res_or_pair};
    end
    res0 = res_list{1};

    vis_str = 'on';
    if ~show_figure
        vis_str = 'off';
    end

    fig = figure('Name', 'Saibashi Wing Section & 3D Preview', ...
                 'Color', 'w', ...
                 'Visible', vis_str, ...
                 'Position', [80, 100, 1200, 500]);

    % --- 左側: 翼型断面（XZ断面視：楕円主桁・円リアスパー・共通外接線・菜箸） ---
    ax1 = subplot(1, 2, 1, 'Parent', fig);
    hold(ax1, 'on');
    grid(ax1, 'on');
    axis(ax1, 'equal');

    draw_xz_airfoil_section(ax1, res_list);
    if isempty(title_str)
        title(ax1, 'Wing Cross-Section (XZ: Airfoil + Ellipse Main + Rear + Saibashi)');
    else
        title(ax1, ['XZ Section: ', title_str], 'Interpreter', 'none');
    end
    xlabel(ax1, 'X (Chord) [mm]');
    ylabel(ax1, 'Z (Up) [mm]');

    % --- 右側: 3D全体プレビュー ---
    ax2 = subplot(1, 2, 2, 'Parent', fig);
    hold(ax2, 'on');
    grid(ax2, 'on');
    axis(ax2, 'equal');

    draw_3d_assembly(ax2, res_list);
    title(ax2, '3D Assembly Preview (Ellipse Main Spar + Rear Spar + Cut Saibashi)');
    xlabel(ax2, 'X (Chord) [mm]');
    ylabel(ax2, 'Y (Span) [mm]');
    zlabel(ax2, 'Z (Up) [mm]');
    view(ax2, 32, 22);
    camlight(ax2, 'headlight');
    lighting(ax2, 'gouraud');

    % 翼型範囲に合わせてXZ断面の余白を適度に調整
    if ~isempty(res0.wing_sec)
        if isfield(res0.wing_sec, 'outline_X')
            x_lo = min(res0.wing_sec.outline_X);
            x_hi = max(res0.wing_sec.outline_X);
            pad  = 0.05 * (x_hi - x_lo);
            xlim(ax1, [x_lo - pad, x_hi + pad]);
        elseif isfield(res0.wing_sec, 'chord')
            c = res0.wing_sec.chord;
            xlim(ax1, [-0.05*c, 1.05*c]);
        end
    end
end

%% ===== XZ断面（2D投影）描画：翼型・楕円主桁・円リアスパー・共通外接線・菜箸 =====
function draw_xz_airfoil_section(ax, res_list)
    res0 = res_list{1};
    th   = linspace(0, 2*pi, 200);

    % 1. 翼型輪郭（.dat由来または.scr実寸外形）
    if ~isempty(res0.wing_sec)
        sec = res0.wing_sec;
        if isfield(sec, 'outline_X')
            plot(ax, sec.outline_X, sec.outline_Z, '-', 'Color', [0.25, 0.25, 0.25], 'LineWidth', 1.3);
        elseif isfield(sec, 'X')
            plot(ax, sec.X, sec.Z_upper, '-', 'Color', [0.25, 0.25, 0.25], 'LineWidth', 1.3);
            plot(ax, sec.X, sec.Z_lower, '-', 'Color', [0.25, 0.25, 0.25], 'LineWidth', 1.3);
            plot(ax, [0, sec.chord], [0, 0], ':', 'Color', [0.7, 0.7, 0.7], 'LineWidth', 0.8);
        end
    end

    % 2. 主桁（傾き楕円断面）
    C1 = res0.main.C;
    a1 = res0.main.a;
    b1 = res0.main.b;
    tilt_deg = 0;
    if isfield(res0.main, 'tilt_deg'), tilt_deg = res0.main.tilt_deg; end
    ca = cosd(tilt_deg); sa = sind(tilt_deg);
    ex = a1 * cos(th); ez = b1 * sin(th);
    fill(ax, C1(1) + ca*ex - sa*ez, C1(2) + sa*ex + ca*ez, [0.85, 0.87, 0.92], ...
         'EdgeColor', [0.2, 0.25, 0.35], 'LineWidth', 1.5, 'FaceAlpha', 0.65);
    plot(ax, C1(1), C1(2), 'k+', 'MarkerSize', 6);

    % 3. リアスパー（円断面）
    C2 = res0.rear.C;
    R2 = res0.rear.R;
    fill(ax, C2(1) + R2*cos(th), C2(2) + R2*sin(th), [0.80, 0.88, 0.96], ...
         'EdgeColor', [0.15, 0.35, 0.60], 'LineWidth', 1.5, 'FaceAlpha', 0.65);
    plot(ax, C2(1), C2(2), 'k+', 'MarkerSize', 6);

    % 4. 各菜箸（上側／下側）＋共通外接線
    strut_colors = {[0.95, 0.65, 0.20], [0.25, 0.72, 0.55]};
    for k = 1:numel(res_list)
        r = res_list{k};
        f = r.frame;
        col = strut_colors{mod(k-1, numel(strut_colors)) + 1};

        idx_half = (r.phi >= 0);
        xm = r.X_main_3d(1, idx_half);
        zm = r.X_main_3d(3, idx_half);
        xr = r.X_rear_3d(1, idx_half);
        zr = r.X_rear_3d(3, idx_half);

        patch(ax, [xm, fliplr(xr)], [zm, fliplr(zr)], col, ...
              'EdgeColor', 'none', 'FaceAlpha', 0.80);

        p_out_1 = f.Q1 + r.r_out * f.e_u + r.w_main_ref * f.e_w;
        p_out_2 = f.Q1 + r.r_out * f.e_u + r.w_rear_ref * f.e_w;
        w_in_1  = interp1(r.phi, r.w_main, pi, 'linear');
        w_in_2  = interp1(r.phi, r.w_rear, pi, 'linear');
        p_in_1  = f.Q1 - r.r_out * f.e_u + w_in_1 * f.e_w;
        p_in_2  = f.Q1 - r.r_out * f.e_u + w_in_2 * f.e_w;

        plot(ax, [p_out_1(1), p_out_2(1)], [p_out_1(3), p_out_2(3)], 'r-', 'LineWidth', 1.8);
        plot(ax, [p_in_1(1), p_in_2(1)], [p_in_1(3), p_in_2(3)], 'k-', 'LineWidth', 1.0);
        plot(ax, xm, zm, 'k-', 'LineWidth', 1.4);
        plot(ax, xr, zr, 'k-', 'LineWidth', 1.4);

        % 共通外接線（マゼンタ破線）
        T1 = r.tangent.T1;
        T2 = r.tangent.T2;
        tv = r.tangent.t;
        pt1 = T1 - 22 * tv;
        pt2 = T2 + 22 * tv;
        plot(ax, [pt1(1), pt2(1)], [pt1(2), pt2(2)], 'm--', 'LineWidth', 1.3);
    end
end

%% ===== 3Dアセンブリ描画 =====
function draw_3d_assembly(ax, res_list)
    res0 = res_list{1};
    span_len = max(120, 3.0 * max(res0.main.a, res0.main.b));

    % 主桁（傾き楕円柱）
    tilt_deg = 0;
    if isfield(res0.main, 'tilt_deg'), tilt_deg = res0.main.tilt_deg; end
    draw_ellipse_cylinder_3d(ax, res0.main.C, res0.main.a, res0.main.b, tilt_deg, ...
                             -span_len/2, span_len/2, [0.28, 0.32, 0.40], 0.50);

    % リアスパー（円柱）
    draw_ellipse_cylinder_3d(ax, res0.rear.C, res0.rear.R, res0.rear.R, 0, ...
                             -span_len/2, span_len/2, [0.22, 0.45, 0.68], 0.55);

    % 菜箸（カット後外周面）
    strut_colors = {[0.95, 0.65, 0.20], [0.25, 0.72, 0.55]};
    for k = 1:numel(res_list)
        r = res_list{k};
        f = r.frame;
        col = strut_colors{mod(k-1, numel(strut_colors)) + 1};

        N_phi = numel(r.phi);
        N_w   = 14;
        X_s = zeros(N_w, N_phi);
        Y_s = zeros(N_w, N_phi);
        Z_s = zeros(N_w, N_phi);
        for j = 1:N_phi
            radial = r.r_out * (cos(r.phi(j)) * f.e_u + sin(r.phi(j)) * f.e_v);
            w_vec  = linspace(r.w_main(j), r.w_rear(j), N_w);
            for i = 1:N_w
                pt = f.Q1 + radial + w_vec(i) * f.e_w;
                X_s(i, j) = pt(1);
                Y_s(i, j) = pt(2);
                Z_s(i, j) = pt(3);
            end
        end
        surf(ax, X_s, Y_s, Z_s, 'FaceColor', col, 'EdgeColor', 'none', 'FaceAlpha', 0.92);
        plot3(ax, r.X_main_3d(1,:), r.X_main_3d(2,:), r.X_main_3d(3,:), 'k-', 'LineWidth', 1.6);
        plot3(ax, r.X_rear_3d(1,:), r.X_rear_3d(2,:), r.X_rear_3d(3,:), 'k-', 'LineWidth', 1.6);

        % 基準線 (phi=0: OUTER / TANGENT)
        p_ref_1 = f.Q1 + r.r_out * f.e_u + r.w_main_ref * f.e_w;
        p_ref_2 = f.Q1 + r.r_out * f.e_u + r.w_rear_ref * f.e_w;
        plot3(ax, [p_ref_1(1), p_ref_2(1)], [p_ref_1(2), p_ref_2(2)], [p_ref_1(3), p_ref_2(3)], ...
              'r-', 'LineWidth', 2.0);
    end
end

%% ===== Y軸に沿う傾き楕円柱（円柱含む）描画 =====
function draw_ellipse_cylinder_3d(ax, C_xz, a, b, tilt_deg, y_min, y_max, color_rgb, alpha_val)
    th = linspace(0, 2*pi, 64);
    yv = linspace(y_min, y_max, 8);
    [TH, YY] = meshgrid(th, yv);
    ca = cosd(tilt_deg); sa = sind(tilt_deg);
    ex = a * cos(TH); ez = b * sin(TH);
    XX = C_xz(1) + ca*ex - sa*ez;
    ZZ = C_xz(2) + sa*ex + ca*ez;
    surf(ax, XX, YY, ZZ, 'FaceColor', color_rgb, 'EdgeColor', 'none', 'FaceAlpha', alpha_val);
end
