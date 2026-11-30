%% 翼型補間・楕円主桁相貫ソルバー・区間一括PDF出力の自動検証スクリプト
%
% 検証内容:
%   1. サンプル翼型 .dat（Selig形式およびLednicer形式）の生成と読み込み検証
%   2. 翼型の線形補間精度（eta = 0, 0.5, 1）の検証
%   3. 楕円主桁 × 円リアスパーの共通外接線条件（楕円上・円上・法線一致・直交）検証
%   4. 楕円柱主桁 × 円筒菜箸、円柱リアスパー × 円筒菜箸の相貫曲面残差 (< 1e-10 mm)
%      および共通接線側(phi=0)が厳密に最長端であることの検証
%   5. 区間一括PDF出力（詰め込み印刷・一体型・分割型）・寸法CSV・翼型付き3Dプレビュー生成確認

clear; clc;
base_dir    = fileparts(mfilename('fullpath'));
airfoil_dir = fullfile(base_dir, 'airfoils');
out_dir     = fullfile(base_dir, 'output_test');
if ~exist(airfoil_dir, 'dir'), mkdir(airfoil_dir); end
if ~exist(out_dir, 'dir'), mkdir(out_dir); end

%% 1. サンプル翼型 .dat の作成（Selig形式2種 + Lednicer形式検証用1種）
root_dat     = fullfile(airfoil_dir, 'sample_root.dat');
tip_dat      = fullfile(airfoil_dir, 'sample_tip.dat');
lednicer_dat = fullfile(out_dir,     'sample_lednicer.dat');

write_naca4_selig(root_dat,     'SAMPLE_ROOT_4415', 0.04, 0.40, 0.15, 61);
write_naca4_selig(tip_dat,      'SAMPLE_TIP_3412',  0.03, 0.40, 0.12, 61);
write_naca4_lednicer(lednicer_dat, 'SAMPLE_LEDNICER_3412', 0.03, 0.40, 0.12, 61);

fprintf('=== 1. 翼型 .dat 読み込みテスト（Selig / Lednicer 両形式） ===\n');
af_root = load_airfoil_dat(root_dat);
af_tip  = load_airfoil_dat(tip_dat);
af_led  = load_airfoil_dat(lednicer_dat);

% Selig と Lednicer で同じ翼型が一致することを確認
xq = linspace(0.05, 0.95, 50);
diff_u = max(abs(interp1(af_tip.x_u, af_tip.z_u, xq) - interp1(af_led.x_u, af_led.z_u, xq)));
diff_l = max(abs(interp1(af_tip.x_l, af_tip.z_l, xq) - interp1(af_led.x_l, af_led.z_l, xq)));
assert(diff_u < 1e-12 && diff_l < 1e-12, 'Selig/Lednicer 読み込み結果が一致しません');
fprintf('  OK! Selig / Lednicer 読み込み一致 (誤差=%.2e)\n', max(diff_u, diff_l));

%% 2. 翼型線形補間の検証
fprintf('\n=== 2. 翼型・コード長の線形補間検証 ===\n');
sec0   = interpolate_wing_section(af_root, af_tip, 1000, 800, 0.0);
sec05  = interpolate_wing_section(af_root, af_tip, 1000, 800, 0.5);
sec1   = interpolate_wing_section(af_root, af_tip, 1000, 800, 1.0);
assert(abs(sec05.chord - 900.0) < 1e-12, 'コード長補間が一致しません');
err_lin_u = max(abs(sec05.zu_norm - 0.5*(sec0.zu_norm + sec1.zu_norm)));
err_lin_l = max(abs(sec05.zl_norm - 0.5*(sec0.zl_norm + sec1.zl_norm)));
assert(err_lin_u < 1e-12 && err_lin_l < 1e-12, '翼型線形補間が厳密一致しません');
fprintf('  OK! eta=0.5 のコード長=%.1f mm, 線形補間誤差=%.2e\n', sec05.chord, max(err_lin_u, err_lin_l));

%% 3. 楕円主桁 × 円リアスパーの共通外接線＆相貫残差検証（上下両方）
fprintf('\n=== 3. 楕円主桁 × 円リアスパーの共通外接線・相貫精度検証 ===\n');
base_cfg = struct();
base_cfg.D_main_x          = 78.0;
base_cfg.D_main_z          = 92.0; % 部分積層による縦長楕円
base_cfg.main_pos_c        = 0.30;
base_cfg.main_z_align      = 'mid';
base_cfg.D_rear            = 22.0;
base_cfg.rear_pos_c        = 0.72;
base_cfg.rear_z_align      = 'mid';
base_cfg.d_strut           = 12.0;
base_cfg.t_strut           = 0.5;
base_cfg.cut_reference     = 'outer';
base_cfg.tangent_clearance = 0.0;

sides = {'top', 'bottom'};
res_pair = cell(1, 2);
for k = 1:2
    cfg_k = base_cfg;
    cfg_k.wing_sec     = sec05;
    cfg_k.tangent_side = sides{k};
    r = compute_saibashi_intersection(cfg_k);
    res_pair{k} = r;

    % (a) 共通外接線の厳密条件チェック
    % 1. T1 が楕円上にあること
    d1 = r.tangent.T1 - r.main.C;
    ell_err = abs((d1(1)/r.main.a)^2 + (d1(2)/r.main.b)^2 - 1);
    % 2. T2 が円上にあること
    cir_err = abs(norm(r.tangent.T2 - r.rear.C) - r.rear.R);
    % 3. 接線方向 t と法線 n の直交性
    orth_err = abs(dot(r.tangent.t, r.tangent.n));
    % 4. 楕円上の法線が n と平行であること
    grad_e = [d1(1)/(r.main.a^2); d1(2)/(r.main.b^2)];
    grad_e = grad_e / norm(grad_e);
    norm_err = norm(grad_e - r.tangent.n);

    assert(ell_err < 1e-12 && cir_err < 1e-12 && orth_err < 1e-12 && norm_err < 1e-12, ...
        '共通外接線条件を満たしません (%s)', sides{k});

    % (b) 相貫曲線上の全点が楕円柱・円柱表面を満たすこと
    res_main_err = max_ellipse_residual(r.X_main_3d, r.main.C, r.main.a, r.main.b);
    res_rear_err = max_ellipse_residual(r.X_rear_3d, r.rear.C, r.rear.R, r.rear.R);
    assert(res_main_err < 1e-10, '主桁楕円側残差が大きすぎます: %g', res_main_err);
    assert(res_rear_err < 1e-10, 'リアスパー円側残差が大きすぎます: %g', res_rear_err);

    % (c) 共通接線側 (phi=0) が菜箸の最長端であること
    assert(abs(r.L_ref - r.L_total_max) < 1e-5, ...
        '共通接線側(phi=0)が最長端と一致しません: L_ref=%.6f, L_max=%.6f', r.L_ref, r.L_total_max);
    assert(abs(r.L_ref - r.L_tan) < 1e-5, ...
        '共通接線長 L_tan と最長端長が一致しません');

    fprintf('  OK! [%s] 接線誤差=%.2e, 相貫残差(主桁=%.2e, リア=%.2e), L_max=%.2f mm\n', ...
        upper(sides{k}), max([ell_err, cir_err, orth_err, norm_err]), ...
        res_main_err, res_rear_err, r.L_total_max);
end

%% 4. 区間一括PDF出力（自動詰め込み・一体型＋分割型混在）とCSV検証
fprintf('\n=== 4. 区間一括PDF出力（詰め込み印刷）＆CSV出力テスト ===\n');
span_y_list = [0, 1000, 2000];
chord_r = 980; chord_t = 620; % 翼根は長く(split)、翼端は短く(combined)なるよう設定
items = {};
for i = 1:numel(span_y_list)
    y_pos = span_y_list(i);
    sec_i = interpolate_wing_section(af_root, af_tip, chord_r, chord_t, y_pos / 2000);
    for s = 1:2
        cfg_i = base_cfg;
        cfg_i.wing_sec     = sec_i;
        cfg_i.tangent_side = sides{s};
        res_i = compute_saibashi_intersection(cfg_i);
        items{end+1} = struct('res', res_i, ...
                              'label', sprintf('SEC1_y%04.0f_%s', y_pos, upper(sides{s})), ...
                              'span_y', y_pos); %#ok<SAGROW>
    end
end

pdf_opts = struct('section_name', 'SEC1_BATCH', 'paper_size', 'A4', ...
                  'layout_mode', 'auto', 'pack_on_sheet', true, 'export_csv', true);
rep = export_saibashi_pdf(items, out_dir, pdf_opts);

assert(~isempty(rep.pdf_files) && all(cellfun(@(p) exist(p,'file') == 2, rep.pdf_files)), ...
    '一括PDFが生成されていません');
assert(exist(rep.csv_file, 'file') == 2, 'CSVファイルが生成されていません');
disp(rep.summary);
fprintf('  OK! 一括PDF (%d 枚) および CSV 生成完了\n', numel(rep.pdf_files));

%% 5. 翼型付き断面＆3Dプレビュー画像生成確認
fprintf('\n=== 5. 翼型付き断面＆3Dプレビュー描画テスト ===\n');
fig_p = plot_saibashi_3d(res_pair, false, 'Mid-Span Section (c=900 mm, TOP & BOTTOM)');
png_p = fullfile(out_dir, 'test_airfoil_ellipse_preview.png');
exportgraphics(fig_p, png_p, 'Resolution', 150);
close(fig_p);
assert(exist(png_p, 'file') == 2, 'プレビュー画像が生成されていません');
fprintf('  OK! プレビュー保存確認: %s\n', png_p);

fprintf('\n>>> すべての検証テストに合格しました！ <<<\n');

%% ===== 補助関数: 楕円柱表面の幾何残差チェック [mm相当] =====
function max_err = max_ellipse_residual(X3d, C_xz, a, b)
    dx = X3d(1, :) - C_xz(1);
    dz = X3d(3, :) - C_xz(2);
    % 無次元残差 |x^2/a^2 + z^2/b^2 - 1| に代表半径を掛けた距離換算誤差
    max_err = max(abs((dx/a).^2 + (dz/b).^2 - 1)) * max(a, b);
end

%% ===== 補助関数: NACA 4桁翼型データ生成（Selig / Lednicer形式） =====
function [xu, zu, xl, zl] = naca4_coords(m, p, t, n_pts)
    beta = linspace(0, pi, n_pts);
    xc   = 0.5 * (1 - cos(beta));
    yt   = 5 * t * (0.2969*sqrt(xc) - 0.1260*xc - 0.3516*xc.^2 + 0.2843*xc.^3 - 0.1036*xc.^4);
    yc   = zeros(size(xc));
    dyc  = zeros(size(xc));
    for i = 1:numel(xc)
        if xc(i) < p && p > 0
            yc(i)  = (m / p^2) * (2*p*xc(i) - xc(i)^2);
            dyc(i) = (2*m / p^2) * (p - xc(i));
        elseif p > 0
            yc(i)  = (m / (1-p)^2) * ((1 - 2*p) + 2*p*xc(i) - xc(i)^2);
            dyc(i) = (2*m / (1-p)^2) * (p - xc(i));
        end
    end
    th = atan(dyc);
    xu = xc - yt .* sin(th);
    zu = yc + yt .* cos(th);
    xl = xc + yt .* sin(th);
    zl = yc - yt .* cos(th);
    xu(1) = 0; zu(1) = 0; xl(1) = 0; zl(1) = 0;
    xu(end) = 1; zu(end) = 0; xl(end) = 1; zl(end) = 0;
end

function write_naca4_selig(filepath, name_str, m, p, t, n_pts)
    [xu, zu, xl, zl] = naca4_coords(m, p, t, n_pts);
    fid = fopen(filepath, 'w');
    cleanup = onCleanup(@() fclose(fid));
    fprintf(fid, '%s\n', name_str);
    for i = n_pts:-1:1
        fprintf(fid, '%12.7f %12.7f\n', xu(i), zu(i));
    end
    for i = 2:n_pts
        fprintf(fid, '%12.7f %12.7f\n', xl(i), zl(i));
    end
end

function write_naca4_lednicer(filepath, name_str, m, p, t, n_pts)
    [xu, zu, xl, zl] = naca4_coords(m, p, t, n_pts);
    fid = fopen(filepath, 'w');
    cleanup = onCleanup(@() fclose(fid));
    fprintf(fid, '%s\n', name_str);
    fprintf(fid, ' %6.1f  %6.1f\n\n', n_pts, n_pts);
    for i = 1:n_pts
        fprintf(fid, '%12.7f %12.7f\n', xu(i), zu(i));
    end
    fprintf(fid, '\n');
    for i = 1:n_pts
        fprintf(fid, '%12.7f %12.7f\n', xl(i), zl(i));
    end
end
