function app = saibashi_master_gui()
% SAIBASHI_MASTER_GUI 菜箸（楕円主桁―円リアスパー接続部材）切断用マスター作成GUI
%
%   saibashi_master_gui
%
% 起動方法:
%   MATLABのコマンドウィンドウで `saibashi_master_gui` と入力するか、
%   このファイルを開いて「実行」ボタンを押してください。

    base_dir = fileparts(mfilename('fullpath'));
    if ~isempty(base_dir)
        addpath(base_dir);
    end

    % --- アプリ内部状態 ---
    state = struct();
    state.base_dir       = base_dir;
    state.items          = {};
    state.preview_pairs  = {};
    state.checks_per_pos = {};
    state.scr_cache      = [];
    state.scr_cache_path = '';
    state.last_out_dir   = fullfile(base_dir, 'output', 'SECTION_1');
    state.needs_3d_refresh = true;

    % --- メインウィンドウ ---
    fig = uifigure('Name', '菜箸切断マスター作成ツール (Saibashi Master Generator)', ...
                   'Position', [50, 40, 1380, 860], ...
                   'Color', [0.96, 0.97, 0.98], ...
                   'WindowScrollWheelFcn', @(~, evt) on_window_scroll(evt));

    root_grid = uigridlayout(fig, [1, 2]);
    root_grid.ColumnWidth   = {470, '1x'};
    root_grid.Padding       = [10, 10, 10, 10];
    root_grid.ColumnSpacing = 10;

    %% ===== 左ペイン: 2タブ入力エリア（スクロール確実対応）+ 下部アクションボタン =====
    left_grid = uigridlayout(root_grid, [2, 1]);
    left_grid.RowHeight  = {'1x', 110};
    left_grid.Padding    = [0, 0, 0, 0];
    left_grid.RowSpacing = 8;

    ui = struct();
    ui.left_tabs = uitabgroup(left_grid);

    % =========================================================
    % 左タブ1: 基本設定（スクロールなしで菜箸径まで全表示）
    % =========================================================
    tab_basic = uitab(ui.left_tabs, 'Title', '基本設定（必須）', 'BackgroundColor', [1, 1, 1]);
    g_basic = uigridlayout(tab_basic, [5, 1], 'Scrollable', 'on');
    g_basic.Padding    = [8, 8, 8, 8];
    g_basic.RowSpacing = 7;
    % 行高は数値px指定（Scrollable='on' が確実に機能するようにする）
    g_basic.RowHeight  = {84, 152, 114, 114, 128};
    ui.g_basic = g_basic;

    % --- 0. 入力形式 & 区間名 ---
    p_mode = uipanel(g_basic, 'Title', '入力データ形式', ...
                     'FontWeight', 'bold', 'BackgroundColor', [0.94, 0.97, 1.00]);
    g_mode = uigridlayout(p_mode, [2, 2]);
    g_mode.ColumnWidth = {112, '1x'};
    g_mode.RowHeight   = {25, 25};
    g_mode.Padding     = [8, 5, 8, 5];
    g_mode.RowSpacing  = 4;

    uilabel(g_mode, 'Text', '読み込み方式:', 'FontWeight', 'bold');
    ui.source_mode = uidropdown(g_mode, ...
        'Items',     {'CADリブ図面 (.scr) から読み込み', '翼型 (.dat) から線形補間'}, ...
        'ItemsData', {'scr', 'dat'}, ...
        'Value',     'dat', ...
        'ValueChangedFcn', @(~,~) on_source_mode_changed());

    uilabel(g_mode, 'Text', '区間名:');
    ui.section_name = uieditfield(g_mode, 'text', 'Value', 'SECTION_1');

    % --- 1. 翼断面データ & 菜箸位置（3か所） ---
    p_wing = uipanel(g_basic, 'Title', '1. 翼断面データ & 菜箸位置（3か所）', ...
                     'FontWeight', 'bold', 'BackgroundColor', [0.99, 0.99, 1.00]);
    g_wing = uigridlayout(p_wing, [9, 3]);
    g_wing.ColumnWidth   = {122, '1x', 114};
    g_wing.RowHeight     = {25, 30, 25, 25, 25, 25, 25, 16, 24};
    g_wing.Padding       = [8, 6, 8, 6];
    g_wing.RowSpacing    = 4;
    g_wing.ColumnSpacing = 6;
    ui.g_wing = g_wing;

    % Row 1-2: [SCR]
    ui.lbl_scr = uilabel(g_wing, 'Text', 'リブ図面 (.scr):');
    ui.scr_path = uieditfield(g_wing, 'text', 'Value', '');
    g_scr_btn = uigridlayout(g_wing, [1, 2]);
    g_scr_btn.Padding = [0,0,0,0]; g_scr_btn.ColumnSpacing = 4;
    ui.btn_scr     = uibutton(g_scr_btn, 'Text', 'ファイル', 'ButtonPushedFcn', @(~,~) browse_scr_file());
    ui.btn_scr_dir = uibutton(g_scr_btn, 'Text', 'フォルダ', 'ButtonPushedFcn', @(~,~) browse_scr_folder());
    ui.g_scr_btn   = g_scr_btn;

    ui.lbl_scr_info = uilabel(g_wing, 'Text', '（単一 .scr ファイル、または1枚ずつの .scr が入ったフォルダを選択）', ...
                              'FontSize', 9.5, 'FontColor', [0.22, 0.38, 0.58], 'WordWrap', 'on');
    ui.lbl_scr_info.Layout.Column = [1, 3];

    % Row 3-6: [DAT]（SCRモード時は行高0で折りたたむ）
    ui.lbl_af_root = uilabel(g_wing, 'Text', '翼根 翼型 (.dat):');
    ui.af_root     = uieditfield(g_wing, 'text', 'Value', fullfile(base_dir, 'airfoils', 'sample_root.dat'));
    ui.btn_af_root = uibutton(g_wing, 'Text', '参照...', 'ButtonPushedFcn', @(~,~) browse_airfoil('root'));

    ui.lbl_af_tip = uilabel(g_wing, 'Text', '翼端 翼型 (.dat):');
    ui.af_tip     = uieditfield(g_wing, 'text', 'Value', fullfile(base_dir, 'airfoils', 'sample_tip.dat'));
    ui.btn_af_tip = uibutton(g_wing, 'Text', '参照...', 'ButtonPushedFcn', @(~,~) browse_airfoil('tip'));

    ui.lbl_chord = uilabel(g_wing, 'Text', '翼根/翼端コード [mm]:');
    g_ch = uigridlayout(g_wing, [1, 2]);
    g_ch.Layout.Column = [2, 3]; g_ch.Padding = [0,0,0,0]; g_ch.ColumnSpacing = 6;
    ui.chord_root = uieditfield(g_ch, 'numeric', 'Value', 980.0, 'Limits', [10, 5000], 'ValueDisplayFormat', '%.1f');
    ui.chord_tip  = uieditfield(g_ch, 'numeric', 'Value', 760.0, 'Limits', [10, 5000], 'ValueDisplayFormat', '%.1f');
    ui.g_ch       = g_ch;

    ui.lbl_span = uilabel(g_wing, 'Text', '区間スパン長 [mm]:');
    ui.span_length = uieditfield(g_wing, 'numeric', 'Value', 2000.0, 'Limits', [1, 20000], 'ValueDisplayFormat', '%.1f');
    ui.span_length.Layout.Column = [2, 3];

    % Row 7-9: [共通] 菜箸位置3か所 + 生成面
    uilabel(g_wing, 'Text', '菜箸位置1〜3 [mm]:');
    g_pos = uigridlayout(g_wing, [1, 3]);
    g_pos.Layout.Column = [2, 3]; g_pos.Padding = [0,0,0,0]; g_pos.ColumnSpacing = 5;
    ui.y1 = uieditfield(g_pos, 'numeric', 'Value', 400.0,  'Limits', [0, 30000], 'ValueDisplayFormat', '%.1f');
    ui.y2 = uieditfield(g_pos, 'numeric', 'Value', 1000.0, 'Limits', [0, 30000], 'ValueDisplayFormat', '%.1f');
    ui.y3 = uieditfield(g_pos, 'numeric', 'Value', 1600.0, 'Limits', [0, 30000], 'ValueDisplayFormat', '%.1f');

    lbl_hint = uilabel(g_wing, 'Text', '※ 区間翼根端を 0 mm とした距離 [mm] を3か所指定', ...
                       'FontSize', 9.5, 'FontColor', [0.4, 0.45, 0.52]);
    lbl_hint.Layout.Column = [1, 3];

    uilabel(g_wing, 'Text', '生成する面:');
    g_side = uigridlayout(g_wing, [1, 2]);
    g_side.Layout.Column = [2, 3]; g_side.Padding = [0,0,0,0];
    ui.chk_top    = uicheckbox(g_side, 'Text', '上側 (TOP)',    'Value', true);
    ui.chk_bottom = uicheckbox(g_side, 'Text', '下側 (BOTTOM)', 'Value', true);

    % --- 2. 主桁（楕円） ---
    p_main = uipanel(g_basic, 'Title', '2. 主桁（楕円断面 / 傾き対応）', ...
                     'FontWeight', 'bold', 'BackgroundColor', [0.99, 0.99, 1.00]);
    g_main = uigridlayout(p_main, [5, 2]);
    g_main.ColumnWidth = {152, '1x'};
    g_main.RowHeight   = {25, 25, 25, 25, 25};
    g_main.Padding     = [8, 6, 8, 6];
    g_main.RowSpacing  = 4;
    ui.g_main = g_main;

    ui.lbl_main_scr_mode = uilabel(g_main, 'Text', 'SCR時の主桁径指定:');
    ui.main_scr_mode = uidropdown(g_main, ...
        'Items',     {'SCR穴径 + レーザー補正 [mm]', '下の実測 Dx / Dz で上書き'}, ...
        'ItemsData', {'scr_offset', 'override'}, ...
        'Value',     'scr_offset', ...
        'ValueChangedFcn', @(~,~) update_control_enable_state());

    ui.lbl_main_laser_off = uilabel(g_main, 'Text', '主桁レーザー補正 [mm]:');
    ui.main_laser_offset  = uieditfield(g_main, 'numeric', 'Value', 0.00, 'Limits', [-5, 10], 'ValueDisplayFormat', '%.3f');

    ui.lbl_main_d = uilabel(g_main, 'Text', '横径 Dx / 縦径 Dz [mm]:');
    g_md = uigridlayout(g_main, [1, 2]); g_md.Padding = [0,0,0,0]; g_md.ColumnSpacing = 6;
    ui.D_main_x = uieditfield(g_md, 'numeric', 'Value', 78.0, 'Limits', [1, 500], 'ValueDisplayFormat', '%.3f');
    ui.D_main_z = uieditfield(g_md, 'numeric', 'Value', 88.0, 'Limits', [1, 500], 'ValueDisplayFormat', '%.3f');

    ui.lbl_main_pos = uilabel(g_main, 'Text', '弦方向位置 [%c]:');
    ui.main_pos_pct = uieditfield(g_main, 'numeric', 'Value', 30.0, 'Limits', [5, 90], 'ValueDisplayFormat', '%.1f');

    ui.lbl_main_align = uilabel(g_main, 'Text', '上下位置基準:');
    ui.main_z_align   = uidropdown(g_main, ...
        'Items',     {'翼厚中央 (mid)', '上面接 (upper)', '下面接 (lower)', '翼弦線 (chord)'}, ...
        'ItemsData', {'mid', 'upper', 'lower', 'chord'}, 'Value', 'mid');

    % --- 3. リアスパー（円） ---
    p_rear = uipanel(g_basic, 'Title', '3. リアスパー（円断面）', ...
                     'FontWeight', 'bold', 'BackgroundColor', [0.99, 0.99, 1.00]);
    g_rear = uigridlayout(p_rear, [5, 2]);
    g_rear.ColumnWidth = {152, '1x'};
    g_rear.RowHeight   = {25, 25, 25, 25, 25};
    g_rear.Padding     = [8, 6, 8, 6];
    g_rear.RowSpacing  = 4;
    ui.g_rear = g_rear;

    ui.lbl_rear_scr_mode = uilabel(g_rear, 'Text', 'SCR時のリア径指定:');
    ui.rear_scr_mode = uidropdown(g_rear, ...
        'Items',     {'下の実測外径で上書き [mm]', 'SCR穴径 + レーザー補正 [mm]'}, ...
        'ItemsData', {'override', 'scr_offset'}, ...
        'Value',     'override', ...
        'ValueChangedFcn', @(~,~) update_control_enable_state());

    ui.lbl_rear_laser_off = uilabel(g_rear, 'Text', 'リアレーザー補正 [mm]:');
    ui.rear_laser_offset  = uieditfield(g_rear, 'numeric', 'Value', 0.362, 'Limits', [-5, 10], 'ValueDisplayFormat', '%.3f');

    ui.lbl_rear_d = uilabel(g_rear, 'Text', 'リアスパー外径 [mm]:');
    ui.D_rear     = uieditfield(g_rear, 'numeric', 'Value', 17.856, 'Limits', [1, 300], 'ValueDisplayFormat', '%.3f');

    ui.lbl_rear_pos = uilabel(g_rear, 'Text', '弦方向位置 [%c]:');
    ui.rear_pos_pct = uieditfield(g_rear, 'numeric', 'Value', 72.0, 'Limits', [10, 95], 'ValueDisplayFormat', '%.1f');

    ui.lbl_rear_align = uilabel(g_rear, 'Text', '上下位置基準:');
    ui.rear_z_align   = uidropdown(g_rear, ...
        'Items',     {'翼厚中央 (mid)', '上面接 (upper)', '下面接 (lower)', '翼弦線 (chord)'}, ...
        'ItemsData', {'mid', 'upper', 'lower', 'chord'}, 'Value', 'mid');

    % --- 4. 菜箸（外径・肉厚・自動調整ON/OFF） ---
    p_strut = uipanel(g_basic, 'Title', '4. 菜箸（外径・干渉/飛び出し自動調整）', ...
                      'FontWeight', 'bold', 'BackgroundColor', [1.00, 0.99, 0.95]);
    g_strut = uigridlayout(p_strut, [3, 2]);
    g_strut.ColumnWidth = {152, '1x'};
    g_strut.RowHeight   = {26, 24, 24};
    g_strut.Padding     = [8, 6, 8, 6];
    g_strut.RowSpacing  = 4;

    uilabel(g_strut, 'Text', '菜箸 外径 d / 肉厚 t [mm]:', 'FontWeight', 'bold');
    g_sd = uigridlayout(g_strut, [1, 2]); g_sd.Padding = [0,0,0,0]; g_sd.ColumnSpacing = 6;
    ui.d_strut = uieditfield(g_sd, 'numeric', 'Value', 12.0, 'Limits', [1, 100], 'ValueDisplayFormat', '%.2f');
    ui.t_strut = uieditfield(g_sd, 'numeric', 'Value', 0.5,  'Limits', [0, 20],  'ValueDisplayFormat', '%.2f');

    ui.chk_auto_tilt = uicheckbox(g_strut, 'Text', '翼型飛び出し時に菜箸の傾きを自動調整', 'Value', true);
    ui.chk_auto_tilt.Layout.Column = [1, 2];

    ui.chk_miter_rear = uicheckbox(g_strut, 'Text', 'リアスパー側干渉時は双方を削って回避（留め切り）', 'Value', true);
    ui.chk_miter_rear.Layout.Column = [1, 2];

    % =========================================================
    % 左タブ2: 詳細・PDF出力設定
    % =========================================================
    tab_detail = uitab(ui.left_tabs, 'Title', '詳細・PDF/DXF出力', 'BackgroundColor', [1, 1, 1]);
    g_detail = uigridlayout(tab_detail, [3, 1], 'Scrollable', 'on');
    g_detail.Padding    = [8, 8, 8, 8];
    g_detail.RowSpacing = 10;
    g_detail.RowHeight  = {268, 152, 102};

    % --- A. 1:1 実寸PDF / 2D DXF 出力設定 ---
    p_pdf = uipanel(g_detail, 'Title', '1:1 実寸PDF / 2D DXF 出力設定（Trotec Ruby対応）', ...
                    'FontWeight', 'bold', 'BackgroundColor', [0.99, 0.99, 1.00]);
    g_pdf = uigridlayout(p_pdf, [8, 3]);
    g_pdf.ColumnWidth   = {140, '1x', 68};
    g_pdf.RowHeight     = {26, 26, 24, 24, 26, 26, 24, 26};
    g_pdf.Padding       = [8, 6, 8, 6];
    g_pdf.RowSpacing    = 5;
    g_pdf.ColumnSpacing = 6;

    uilabel(g_pdf, 'Text', 'PDF用紙 / 分割方式:');
    g_pl = uigridlayout(g_pdf, [1, 2]);
    g_pl.Layout.Column = [2, 3]; g_pl.Padding = [0,0,0,0]; g_pl.ColumnSpacing = 6;
    ui.paper_size  = uidropdown(g_pl, ...
        'Items',     {'A4 & A3 両方', 'A4 横のみ', 'A3 横のみ'}, ...
        'ItemsData', {'both', 'A4', 'A3'}, ...
        'Value',     'both');
    ui.layout_mode = uidropdown(g_pl, ...
        'Items',     {'自動つなぎ分割', '両端帯のみ', '強制一体'}, ...
        'ItemsData', {'auto_tile', 'ends_only', 'combined'}, ...
        'Value',     'auto_tile');

    uilabel(g_pdf, 'Text', '円周/継ぎのりしろ[mm]:');
    g_ob = uigridlayout(g_pdf, [1, 2]);
    g_ob.Layout.Column = [2, 3]; g_ob.Padding = [0,0,0,0]; g_ob.ColumnSpacing = 6;
    ui.overlap_mm   = uieditfield(g_ob, 'numeric', 'Value', 10.0, 'Limits', [0, 30], 'ValueDisplayFormat', '%.1f');
    ui.band_tail_mm = uieditfield(g_ob, 'numeric', 'Value', 15.0, 'Limits', [5, 40], 'ValueDisplayFormat', '%.1f');

    ui.chk_pack = uicheckbox(g_pdf, 'Text', 'PDF: 1ページに複数本詰めて高密度印刷', 'Value', true);
    ui.chk_pack.Layout.Column = [1, 3];

    lbl_dxf_note = uilabel(g_pdf, 'Text', 'DXF仕様: 切断=赤 / 用紙枠=黄 / 文字=標準 (単一レイヤー・点線なし)', ...
                           'FontSize', 9.2, 'FontColor', [0.22, 0.38, 0.58]);
    lbl_dxf_note.Layout.Column = [1, 3];

    uilabel(g_pdf, 'Text', 'DXF用紙サイズ:');
    ui.dxf_sheet_mode = uidropdown(g_pdf, ...
        'Items',     {'自動フィット (全本に最小枠)', 'Trotec最大 (1245×710 mm)', 'A3 横 (420×297 mm)', 'A4 横 (297×210 mm)', 'カスタム (横×縦を指定)'}, ...
        'ItemsData', {'auto', 'trotec_max', 'a3', 'a4', 'custom'}, ...
        'Value',     'auto', ...
        'ValueChangedFcn', @(~,~) update_control_enable_state());
    ui.dxf_sheet_mode.Layout.Column = [2, 3];

    uilabel(g_pdf, 'Text', 'DXF用紙 横×縦 [mm]:');
    g_dxf_wh = uigridlayout(g_pdf, [1, 2]);
    g_dxf_wh.Layout.Column = [2, 3]; g_dxf_wh.Padding = [0,0,0,0]; g_dxf_wh.ColumnSpacing = 6;
    ui.dxf_sheet_w = uieditfield(g_dxf_wh, 'numeric', 'Value', 1245.0, 'Limits', [20, 5000], 'ValueDisplayFormat', '%.1f');
    ui.dxf_sheet_h = uieditfield(g_dxf_wh, 'numeric', 'Value', 710.0,  'Limits', [20, 5000], 'ValueDisplayFormat', '%.1f');

    ui.chk_csv = uicheckbox(g_pdf, 'Text', '切り出し寸法一覧 CSV も同時出力', 'Value', true);
    ui.chk_csv.Layout.Column = [1, 3];

    uilabel(g_pdf, 'Text', '出力フォルダ:');
    ui.output_dir = uieditfield(g_pdf, 'text', 'Value', fullfile(base_dir, 'output'));
    uibutton(g_pdf, 'Text', '選択...', 'ButtonPushedFcn', @(~,~) browse_output_dir());

    % --- B. 菜箸・クリアランス詳細 ---
    p_sdet = uipanel(g_detail, 'Title', '菜箸カット・クリアランス詳細', ...
                     'FontWeight', 'bold', 'BackgroundColor', [0.99, 0.99, 1.00]);
    g_sdet = uigridlayout(p_sdet, [4, 2]);
    g_sdet.ColumnWidth = {168, '1x'};
    g_sdet.RowHeight   = {26, 26, 26, 26};
    g_sdet.Padding     = [8, 6, 8, 6];
    g_sdet.RowSpacing  = 5;

    uilabel(g_sdet, 'Text', '相貫カット基準面:');
    ui.cut_reference = uidropdown(g_sdet, ...
        'Items',     {'外周面基準 (outer)', '内周面基準 (inner: 内壁干渉回避)'}, ...
        'ItemsData', {'outer', 'inner'}, 'Value', 'outer');

    uilabel(g_sdet, 'Text', '共通接線クリアランス [mm]:');
    ui.clearance = uieditfield(g_sdet, 'numeric', 'Value', 0.0, 'Limits', [-5, 20], 'ValueDisplayFormat', '%.2f');

    uilabel(g_sdet, 'Text', '翼型余裕 / 最小菜箸隙間 [mm]:');
    g_chk = uigridlayout(g_sdet, [1, 2]); g_chk.Padding = [0,0,0,0]; g_chk.ColumnSpacing = 6;
    ui.skin_margin   = uieditfield(g_chk, 'numeric', 'Value', 0.0, 'Limits', [-5, 20], 'ValueDisplayFormat', '%.2f');
    ui.min_strut_gap = uieditfield(g_chk, 'numeric', 'Value', 1.0, 'Limits', [0, 50],  'ValueDisplayFormat', '%.2f');

    uilabel(g_sdet, 'Text', '双方削り突き合わせ隙間 [mm]:');
    ui.miter_gap = uieditfield(g_sdet, 'numeric', 'Value', 0.0, 'Limits', [0, 10], 'ValueDisplayFormat', '%.2f');

    % --- C. DATモード時 Z微調整・プランク厚 ---
    p_zdet = uipanel(g_detail, 'Title', '翼型(.dat)モード時 Z微調整・プランク厚', ...
                     'FontWeight', 'bold', 'BackgroundColor', [0.99, 0.99, 1.00]);
    g_zdet = uigridlayout(p_zdet, [2, 2]);
    g_zdet.ColumnWidth = {168, '1x'};
    g_zdet.RowHeight   = {26, 26};
    g_zdet.Padding     = [8, 6, 8, 6];
    g_zdet.RowSpacing  = 5;

    uilabel(g_zdet, 'Text', '主桁 Z調整 / プランク厚 [mm]:');
    g_mz = uigridlayout(g_zdet, [1, 2]); g_mz.Padding = [0,0,0,0]; g_mz.ColumnSpacing = 6;
    ui.main_z_offset = uieditfield(g_mz, 'numeric', 'Value', 0.0, 'ValueDisplayFormat', '%.2f');
    ui.main_plank_t  = uieditfield(g_mz, 'numeric', 'Value', 0.0, 'Limits', [0, 50], 'ValueDisplayFormat', '%.2f');

    uilabel(g_zdet, 'Text', 'リア Z調整 / プランク厚 [mm]:');
    g_rz = uigridlayout(g_zdet, [1, 2]); g_rz.Padding = [0,0,0,0]; g_rz.ColumnSpacing = 6;
    ui.rear_z_offset = uieditfield(g_rz, 'numeric', 'Value', 0.0, 'ValueDisplayFormat', '%.2f');
    ui.rear_plank_t  = uieditfield(g_rz, 'numeric', 'Value', 0.0, 'Limits', [0, 50], 'ValueDisplayFormat', '%.2f');

    % --- 下部アクションボタンエリア ---
    btn_panel = uipanel(left_grid, 'BorderType', 'none', 'BackgroundColor', [0.96, 0.97, 0.98]);
    g_btn = uigridlayout(btn_panel, [3, 2]);
    g_btn.RowHeight     = {36, 30, 28};
    g_btn.ColumnWidth   = {'1x', '1x'};
    g_btn.Padding       = [2, 2, 2, 2];
    g_btn.RowSpacing    = 6;
    g_btn.ColumnSpacing = 8;

    ui.btn_calc = uibutton(g_btn, 'Text', '計算 & プレビュー更新', ...
        'FontWeight', 'bold', 'FontSize', 12, ...
        'BackgroundColor', [0.16, 0.45, 0.78], 'FontColor', [1, 1, 1], ...
        'ButtonPushedFcn', @(~,~) run_calculation());

    ui.btn_pdf = uibutton(g_btn, 'Text', '1:1 PDF / DXF 一括出力', ...
        'FontWeight', 'bold', 'FontSize', 12, ...
        'BackgroundColor', [0.13, 0.58, 0.36], 'FontColor', [1, 1, 1], ...
        'ButtonPushedFcn', @(~,~) run_export_pdf());

    ui.output_format = uidropdown(g_btn, ...
        'Items',     {'出力形式: PDF & DXF 両方', '出力形式: PDF のみ', '出力形式: 2D DXF のみ'}, ...
        'ItemsData', {'both', 'pdf', 'dxf'}, ...
        'Value',     'both', ...
        'FontWeight','bold', ...
        'ValueChangedFcn', @(~,~) update_control_enable_state());

    ui.btn_open_dir = uibutton(g_btn, 'Text', '出力フォルダを開く', ...
        'ButtonPushedFcn', @(~,~) open_output_folder());

    ui.btn_save_cfg = uibutton(g_btn, 'Text', '設定を保存 (JSON)', ...
        'ButtonPushedFcn', @(~,~) save_settings_json());
    ui.btn_load_cfg = uibutton(g_btn, 'Text', '設定を読込 (JSON)', ...
        'ButtonPushedFcn', @(~,~) load_settings_json());

    %% ===== 右ペイン: タブ付きプレビュー + 寸法テーブル + ステータス =====
    right_grid = uigridlayout(root_grid, [3, 1]);
    right_grid.RowHeight  = {'1.7x', 222, 60};
    right_grid.Padding    = [0, 0, 0, 0];
    right_grid.RowSpacing = 8;

    ui.tab_group = uitabgroup(right_grid, 'SelectionChangedFcn', @(~, ~) on_tab_changed());

    % タブ1: 3か所の翼断面(XZ)一覧
    ui.tab_xz = uitab(ui.tab_group, 'Title', '1. 翼断面プレビュー（3か所一覧）', ...
                      'BackgroundColor', [1, 1, 1]);
    g_xz = uigridlayout(ui.tab_xz, [3, 1]);
    g_xz.Padding    = [6, 6, 6, 6];
    g_xz.RowSpacing = 4;
    ui.ax_xz = gobjects(3, 1);
    for ax_i = 1:3
        ui.ax_xz(ax_i) = uiaxes(g_xz);
    end

    % タブ2: 3Dアセンブリプレビュー
    ui.tab_3d = uitab(ui.tab_group, 'Title', '2. 3Dアセンブリ', ...
                      'BackgroundColor', [1, 1, 1]);
    g_3d = uigridlayout(ui.tab_3d, [2, 1]);
    g_3d.RowHeight = {30, '1x'};
    g_3d.Padding   = [8, 6, 8, 6];
    g_3d_bar = uigridlayout(g_3d, [1, 7]);
    g_3d_bar.ColumnWidth = {68, 210, 122, 42, 42, 78, '1x'}; g_3d_bar.Padding = [0,0,0,0]; g_3d_bar.ColumnSpacing = 5;
    uilabel(g_3d_bar, 'Text', '表示モード:');
    ui.dd_3d_pos = uidropdown(g_3d_bar, ...
                              'Items', {'区間全体（全リブ＋3か所）', '位置1 拡大', '位置2 拡大', '位置3 拡大'}, ...
                              'ItemsData', [0, 1, 2, 3], 'Value', 0, ...
                              'ValueChangedFcn', @(~,~) update_3d_tab());
    ui.chk_3d_airfoil = uicheckbox(g_3d_bar, 'Text', '全リブ(翼型)を表示', 'Value', true, ...
                                   'ValueChangedFcn', @(~,~) update_3d_tab());
    uibutton(g_3d_bar, 'Text', '拡大+', 'ButtonPushedFcn', @(~,~) zoom_3d(1 / 1.25));
    uibutton(g_3d_bar, 'Text', '縮小-', 'ButtonPushedFcn', @(~,~) zoom_3d(1.25));
    uibutton(g_3d_bar, 'Text', '視点リセット', 'ButtonPushedFcn', @(~,~) update_3d_tab());
    uilabel(g_3d_bar, 'Text', 'ドラッグ:回転 / ホイール:拡大', ...
            'FontColor', [0.4, 0.45, 0.52], 'FontSize', 9.0);
    ui.ax_3d = uiaxes(g_3d);
    configure_3d_axes(ui.ax_3d);

    % タブ3: 展開図カット形状プレビュー
    ui.tab_unfold = uitab(ui.tab_group, 'Title', '3. 展開図プレビュー', ...
                          'BackgroundColor', [1, 1, 1]);
    g_uf = uigridlayout(ui.tab_unfold, [2, 1]);
    g_uf.RowHeight = {30, '1x'};
    g_uf.Padding   = [8, 6, 8, 6];
    g_uf_bar = uigridlayout(g_uf, [1, 3]);
    g_uf_bar.ColumnWidth = {110, 300, '1x'}; g_uf_bar.Padding = [0,0,0,0];
    uilabel(g_uf_bar, 'Text', '表示する部材:');
    ui.dd_uf_item = uidropdown(g_uf_bar, 'Items', {'(未計算)'}, ...
                               'ValueChangedFcn', @(~,~) update_unfold_tab());
    uilabel(g_uf_bar, 'Text', '※ 実際の印刷は「1:1 実寸PDF 一括出力」から行ってください', ...
            'FontColor', [0.4, 0.45, 0.52], 'FontSize', 10);
    ui.ax_uf = uiaxes(g_uf);

    % 中部: 切り出し寸法一覧テーブル
    tbl_panel = uipanel(right_grid, 'Title', '切り出し寸法一覧（計算結果）', ...
                        'FontWeight', 'bold', 'BackgroundColor', [1, 1, 1]);
    g_tbl = uigridlayout(tbl_panel, [1, 1]);
    g_tbl.Padding = [6, 6, 6, 6];
    ui.tbl_summary = uitable(g_tbl, 'ColumnSortable', true);

    % 下部: ステータス＆警告エリア
    ui.status_box = uitextarea(right_grid, 'Editable', 'off', ...
                               'FontSize', 10.5, ...
                               'BackgroundColor', [0.99, 0.99, 1.00], ...
                               'Value', {'準備完了。入力形式を選んで「計算 & プレビュー更新」を押してください。'});

    % 初期モード適用＆自動計算
    sample_scr = fullfile(base_dir, 'scr_samples', 'combined.scr');
    if exist(sample_scr, 'file')
        ui.source_mode.Value = 'scr';
        ui.scr_path.Value    = sample_scr;
        load_scr_and_autofill(sample_scr, true);
    end
    update_control_enable_state();
    run_calculation();

    if nargout > 0
        app = struct();
        app.fig             = fig;
        app.ui              = ui;
        app.load_scr        = @(p, af) load_scr_and_autofill(p, af);
        app.run_calculation = @run_calculation;
        app.run_export_pdf  = @run_export_pdf;
        app.get_state       = @get_state;
    end

    function s = get_state()
        s = state;
    end

    %% ===== UIモード切替・動的折りたたみ・ファイル選択コールバック =====

    function on_source_mode_changed()
        update_control_enable_state();
        if strcmp(ui.source_mode.Value, 'scr') && ~isempty(strtrim(ui.scr_path.Value))
            load_scr_and_autofill(strtrim(ui.scr_path.Value), false);
        end
    end

    function update_control_enable_state()
        is_scr = strcmp(ui.source_mode.Value, 'scr');
        en_scr = bool2onoff(is_scr);
        en_dat = bool2onoff(~is_scr);

        % --- モードに応じて不要な行を折りたたむ（スクロール無しで全表示するため） ---
        if is_scr
            ui.g_wing.RowHeight  = {24, 30, 0, 0, 0, 0, 24, 15, 22};
            ui.g_main.RowHeight  = {24, 24, 24, 0, 0};
            ui.g_rear.RowHeight  = {24, 24, 24, 0, 0};
            ui.g_basic.RowHeight = {82, 166, 110, 110, 112};
        else
            ui.g_wing.RowHeight  = {0, 0, 24, 24, 24, 24, 24, 15, 22};
            ui.g_main.RowHeight  = {0, 0, 24, 24, 24};
            ui.g_rear.RowHeight  = {0, 0, 24, 24, 24};
            ui.g_basic.RowHeight = {82, 218, 110, 110, 112};
        end

        % 表示/非表示の切り替え（折りたたんだ行がチラ見えしないように）
        set_vis({ui.lbl_scr, ui.scr_path, ui.g_scr_btn, ui.lbl_scr_info}, is_scr);
        set_vis({ui.lbl_af_root, ui.af_root, ui.btn_af_root, ...
                 ui.lbl_af_tip, ui.af_tip, ui.btn_af_tip, ...
                 ui.lbl_chord, ui.g_ch, ui.lbl_span, ui.span_length}, ~is_scr);

        set_vis({ui.lbl_main_scr_mode, ui.main_scr_mode, ui.lbl_main_laser_off, ui.main_laser_offset}, is_scr);
        set_vis({ui.lbl_main_pos, ui.main_pos_pct, ui.lbl_main_align, ui.main_z_align}, ~is_scr);

        set_vis({ui.lbl_rear_scr_mode, ui.rear_scr_mode, ui.lbl_rear_laser_off, ui.rear_laser_offset}, is_scr);
        set_vis({ui.lbl_rear_pos, ui.rear_pos_pct, ui.lbl_rear_align, ui.rear_z_align}, ~is_scr);

        % 有効/無効の切り替え
        ui.scr_path.Enable     = en_scr;
        ui.btn_scr.Enable      = en_scr;
        ui.btn_scr_dir.Enable  = en_scr;
        ui.af_root.Enable      = en_dat;
        ui.btn_af_root.Enable  = en_dat;
        ui.af_tip.Enable       = en_dat;
        ui.btn_af_tip.Enable   = en_dat;
        ui.chord_root.Enable   = en_dat;
        ui.chord_tip.Enable    = en_dat;
        ui.span_length.Enable  = en_dat;

        ui.main_scr_mode.Enable     = en_scr;
        is_main_off = is_scr && strcmp(ui.main_scr_mode.Value, 'scr_offset');
        ui.main_laser_offset.Enable = bool2onoff(is_main_off);
        ui.D_main_x.Enable          = bool2onoff(~is_main_off);
        ui.D_main_z.Enable          = bool2onoff(~is_main_off);
        ui.main_pos_pct.Enable      = en_dat;
        ui.main_z_align.Enable      = en_dat;
        ui.main_z_offset.Enable     = en_dat;
        ui.main_plank_t.Enable      = en_dat;

        ui.rear_scr_mode.Enable     = en_scr;
        is_rear_off = is_scr && strcmp(ui.rear_scr_mode.Value, 'scr_offset');
        ui.rear_laser_offset.Enable = bool2onoff(is_rear_off);
        ui.D_rear.Enable            = bool2onoff(~is_rear_off);
        ui.rear_pos_pct.Enable      = en_dat;
        ui.rear_z_align.Enable      = en_dat;
        ui.rear_z_offset.Enable     = en_dat;
        ui.rear_plank_t.Enable      = en_dat;

        fmt    = ui.output_format.Value;
        en_pdf = strcmp(fmt, 'both') || strcmp(fmt, 'pdf');
        en_dxf = strcmp(fmt, 'both') || strcmp(fmt, 'dxf');

        ui.paper_size.Enable     = bool2onoff(en_pdf);
        ui.layout_mode.Enable    = bool2onoff(en_pdf);
        ui.band_tail_mm.Enable   = bool2onoff(en_pdf);
        ui.chk_pack.Enable       = bool2onoff(en_pdf);

        ui.dxf_sheet_mode.Enable = bool2onoff(en_dxf);
        en_dxf_custom = en_dxf && strcmp(ui.dxf_sheet_mode.Value, 'custom');
        ui.dxf_sheet_w.Enable    = bool2onoff(en_dxf_custom);
        ui.dxf_sheet_h.Enable    = bool2onoff(en_dxf_custom);

        if strcmp(fmt, 'pdf')
            ui.btn_pdf.Text = '1:1 実寸PDF 一括出力';
        elseif strcmp(fmt, 'dxf')
            ui.btn_pdf.Text = '2D DXF 一括出力';
        else
            ui.btn_pdf.Text = '1:1 PDF / DXF 一括出力';
        end
    end

    function browse_scr_file()
        start_dir = fullfile(state.base_dir, 'scr_samples');
        if ~exist(start_dir, 'dir'), start_dir = state.base_dir; end
        [fn, fp] = uigetfile({'*.scr', 'AutoCADスクリプト (*.scr)'; '*.*', 'すべてのファイル'}, ...
                             'リブ図面 .scr ファイルを選択', start_dir);
        figure(fig);
        if isequal(fn, 0), return; end
        fullp = fullfile(fp, fn);
        ui.scr_path.Value = fullp;
        if load_scr_and_autofill(fullp, true)
            run_calculation();
        end
    end

    function browse_scr_folder()
        start_dir = fullfile(state.base_dir, 'scr_samples');
        if ~exist(start_dir, 'dir'), start_dir = state.base_dir; end
        sel = uigetdir(start_dir, '1枚ずつのリブ .scr ファイルが入ったフォルダを選択');
        figure(fig);
        if isequal(sel, 0), return; end
        ui.scr_path.Value = sel;
        if load_scr_and_autofill(sel, true)
            run_calculation();
        end
    end

    function ok = load_scr_and_autofill(scr_path_in, update_positions)
        ok = false;
        try
            scr = load_ribs_scr(scr_path_in);
            state.scr_cache      = scr;
            state.scr_cache_path = scr_path_in;

            r0 = scr.ribs(1);
            r1 = scr.ribs(end);
            if scr.is_folder
                src_head = sprintf('フォルダ読込(%dファイル/%dリブ)', scr.n_files, scr.n_ribs);
            else
                src_head = sprintf('読込済(%dリブ)', scr.n_ribs);
            end
            if abs(scr.span_abs_min) > 1e-3
                span_txt = sprintf('区間 0〜%.0f mm [元z:%.0f〜%.0f]', ...
                    scr.span_max, scr.span_abs_min, scr.span_abs_max);
            else
                span_txt = sprintf('区間 0〜%.0f mm', scr.span_max);
            end
            ucs_note = '';
            if ~scr.has_ucs_z
                ucs_note = ' ※_UCS _Oなし';
            end
            ui.lbl_scr_info.Text = sprintf( ...
                '%s: %s%s | 主桁穴 %.2f×%.2f mm (%.2f°) | リア穴 %.2f mm', ...
                src_head, span_txt, ucs_note, ...
                r0.main.Dx_hole, r0.main.Dz_hole, r0.main.tilt_deg, r0.rear.D_hole);
            ui.lbl_scr_info.FontColor = [0.10, 0.35, 0.55];

            if update_positions
                span_w = scr.span_max - scr.span_min;
                ui.y1.Value = round(0.20 * span_w);
                ui.y2.Value = round(0.50 * span_w);
                ui.y3.Value = round(0.80 * span_w);
                ui.D_main_x.Value = round(0.5*(r0.main.Dx_hole + r1.main.Dx_hole), 3);
                ui.D_main_z.Value = round(0.5*(r0.main.Dz_hole + r1.main.Dz_hole), 3);
            end
            ok = true;
        catch ME
            ui.lbl_scr_info.Text      = ['[SCR読込失敗] ', ME.message];
            ui.lbl_scr_info.FontColor = [0.78, 0.12, 0.10];
            set_status({['[SCR読込エラー] ', ME.message]}, true);
        end
    end

    function browse_airfoil(which_end)
        start_dir = fullfile(state.base_dir, 'airfoils');
        if ~exist(start_dir, 'dir'), start_dir = state.base_dir; end
        [fn, fp] = uigetfile({'*.dat;*.txt;*.csv', '翼型データ (*.dat, *.txt, *.csv)'; '*.*', 'すべてのファイル'}, ...
                             '翼型ファイルを選択', start_dir);
        figure(fig);
        if isequal(fn, 0), return; end
        fullp = fullfile(fp, fn);
        if strcmp(which_end, 'root')
            ui.af_root.Value = fullp;
        else
            ui.af_tip.Value  = fullp;
        end
    end

    function browse_output_dir()
        curr = ui.output_dir.Value;
        if ~exist(curr, 'dir'), curr = state.base_dir; end
        sel = uigetdir(curr, 'PDF出力先フォルダを選択');
        figure(fig);
        if isequal(sel, 0), return; end
        ui.output_dir.Value = sel;
    end

    function open_output_folder()
        target_dir = state.last_out_dir;
        if ~exist(target_dir, 'dir')
            target_dir = ui.output_dir.Value;
        end
        if ~exist(target_dir, 'dir')
            set_status({'[情報] 出力フォルダがまだ作成されていません。先にPDF出力を実行してください。'}, true);
            return;
        end
        if ispc
            winopen(target_dir);
        elseif ismac
            system(['open "', target_dir, '"']);
        else
            system(['xdg-open "', target_dir, '"']);
        end
    end

    %% ===== 計算 & プレビュー更新 =====

    function ok = run_calculation()
        ok = false;
        try
            p = read_ui_params();

            if isempty(p.sides)
                error('SaibashiGUI:NoSide', '「上側 (TOP)」または「下側 (BOTTOM)」を少なくとも1つチェックしてください。');
            end

            items          = {};
            preview_pairs  = cell(3, 1);
            checks_per_pos = cell(3, 1);
            all_warnings   = {};

            chk_opts = struct( ...
                'auto_adjust',             p.auto_tilt, ...
                'miter_rear_interference', p.miter_rear, ...
                'miter_gap_mm',            p.miter_gap_mm, ...
                'skin_margin_mm',          p.skin_margin_mm, ...
                'min_strut_gap_mm',        p.min_strut_gap_mm);

            pos_labels = get_span_position_labels(p.span_y_list);

            if strcmp(p.source_mode, 'scr')
                if isempty(p.scr_path) || (~isfile(p.scr_path) && ~isfolder(p.scr_path))
                    error('SaibashiGUI:NoSCR', '有効な .scr ファイルまたはフォルダを選択してください。');
                end
                if isempty(state.scr_cache) || ~strcmp(state.scr_cache_path, p.scr_path)
                    if ~load_scr_and_autofill(p.scr_path, false)
                        return;
                    end
                end
                scr = state.scr_cache;

                if any(p.span_y_list < scr.span_min - 1e-6) || any(p.span_y_list > scr.span_max + 1e-6)
                    error('SaibashiGUI:InvalidSpanSCR', ...
                        '菜箸位置（3か所）は区間翼根端を 0 mm とした範囲 [0.0, %.1f] mm 内で指定してください。', ...
                        scr.span_max);
                end

                for i = 1:3
                    y_pos = p.span_y_list(i);
                    ssec  = interpolate_scr_rib(scr, y_pos);

                    if strcmp(p.main_scr_mode, 'scr_offset')
                        Dx_use = ssec.main.Dx_hole + p.main_laser_offset;
                        Dz_use = ssec.main.Dz_hole + p.main_laser_offset;
                    else
                        Dx_use = p.base_cfg.D_main_x;
                        Dz_use = p.base_cfg.D_main_z;
                    end

                    if strcmp(p.rear_scr_mode, 'override')
                        Dr_use = p.base_cfg.D_rear;
                    else
                        Dr_use = ssec.rear.D_hole + p.rear_laser_offset;
                    end

                    cfg_pair = cell(1, numel(p.sides));
                    for s = 1:numel(p.sides)
                        cfg_i = struct();
                        cfg_i.D_main_x          = Dx_use;
                        cfg_i.D_main_z          = Dz_use;
                        cfg_i.main_tilt_deg     = ssec.main.tilt_deg;
                        cfg_i.main_center       = ssec.main.C;
                        cfg_i.D_rear            = Dr_use;
                        cfg_i.rear_center       = ssec.rear.C;
                        cfg_i.wing_sec          = ssec;
                        cfg_i.d_strut           = p.base_cfg.d_strut;
                        cfg_i.t_strut           = p.base_cfg.t_strut;
                        cfg_i.cut_reference     = p.base_cfg.cut_reference;
                        cfg_i.tangent_clearance = p.base_cfg.tangent_clearance;
                        cfg_i.tangent_side      = p.sides{s};
                        cfg_pair{s} = cfg_i;
                    end

                    [pair_i, chk_i] = check_and_adjust_saibashi(cfg_pair, chk_opts);
                    preview_pairs{i}  = pair_i;
                    checks_per_pos{i} = chk_i;

                    for s = 1:numel(pair_i)
                        res_i = pair_i{s};
                        lbl   = sprintf('%s_%s_%s', p.section_name, pos_labels{i}, upper(p.sides{s}));
                        items{end+1} = struct('res', res_i, 'label', lbl, 'span_y', y_pos, 'pos_name', pos_labels{i}); %#ok<AGROW>
                        for w = 1:numel(res_i.warnings)
                            all_warnings{end+1} = sprintf('[警告 %s] %s', lbl, res_i.warnings{w}); %#ok<AGROW>
                        end
                    end
                    for w = 1:numel(chk_i.warnings)
                        all_warnings{end+1} = sprintf('[%s y=%.0f] %s', pos_labels{i}, y_pos, chk_i.warnings{w}); %#ok<AGROW>
                    end
                end

                src_desc = sprintf('SCR=%s (%dリブ)', get_basename(p.scr_path), scr.n_ribs);
            else
                if any(p.span_y_list < 0) || any(p.span_y_list > p.span_length)
                    error('SaibashiGUI:InvalidSpan', ...
                        '菜箸位置（3か所）はすべて 0 〜 区間スパン長 (%.1f mm) の範囲で指定してください。', p.span_length);
                end
                if p.rear_pos_c <= p.main_pos_c
                    error('SaibashiGUI:InvalidPos', 'リアスパー位置(%%c)は主桁位置(%%c)より後方に設定してください。');
                end

                af_root = load_airfoil_dat(p.af_root_path);
                af_tip  = load_airfoil_dat(p.af_tip_path);

                for i = 1:3
                    y_pos = p.span_y_list(i);
                    eta   = y_pos / p.span_length;
                    wsec  = interpolate_wing_section(af_root, af_tip, p.chord_root, p.chord_tip, eta);

                    cfg_pair = cell(1, numel(p.sides));
                    for s = 1:numel(p.sides)
                        cfg_i = p.base_cfg;
                        cfg_i.wing_sec     = wsec;
                        cfg_i.tangent_side = p.sides{s};
                        cfg_pair{s} = cfg_i;
                    end

                    [pair_i, chk_i] = check_and_adjust_saibashi(cfg_pair, chk_opts);
                    preview_pairs{i}  = pair_i;
                    checks_per_pos{i} = chk_i;

                    for s = 1:numel(pair_i)
                        res_i = pair_i{s};
                        lbl   = sprintf('%s_%s_%s', p.section_name, pos_labels{i}, upper(p.sides{s}));
                        items{end+1} = struct('res', res_i, 'label', lbl, 'span_y', y_pos, 'pos_name', pos_labels{i}); %#ok<AGROW>
                        for w = 1:numel(res_i.warnings)
                            all_warnings{end+1} = sprintf('[警告 %s] %s', lbl, res_i.warnings{w}); %#ok<AGROW>
                        end
                    end
                    for w = 1:numel(chk_i.warnings)
                        all_warnings{end+1} = sprintf('[%s y=%.0f] %s', pos_labels{i}, y_pos, chk_i.warnings{w}); %#ok<AGROW>
                    end
                end

                src_desc = sprintf('DAT: Root=%s, Tip=%s', af_root.name, af_tip.name);
            end

            state.items          = items;
            state.preview_pairs  = preview_pairs;
            state.checks_per_pos = checks_per_pos;
            state.pos_labels     = pos_labels;
            state.params         = p;

            dd_pos_labels = cell(1, 4);
            dd_pos_labels{1} = '区間全体（全リブ＋3か所）';
            for i = 1:3
                dd_pos_labels{i + 1} = sprintf('%s 拡大 (y=%.0f mm, c=%.1f mm)', ...
                    pos_labels{i}, p.span_y_list(i), preview_pairs{i}{1}.wing_sec.chord);
            end
            ui.dd_3d_pos.Items     = dd_pos_labels;
            ui.dd_3d_pos.ItemsData = [0, 1, 2, 3];
            if ~ismember(ui.dd_3d_pos.Value, [0, 1, 2, 3])
                ui.dd_3d_pos.Value = 0;
            end

            item_labels = cellfun(@(it) it.label, items, 'UniformOutput', false);
            ui.dd_uf_item.Items     = item_labels;
            ui.dd_uf_item.ItemsData = 1:numel(items);
            ui.dd_uf_item.Value     = 1;

            update_xz_tab();
            if ui.tab_group.SelectedTab == ui.tab_3d
                update_3d_tab();
            else
                state.needs_3d_refresh = true;
            end
            update_unfold_tab();
            update_summary_table();

            msg_lines = {sprintf('計算完了: %d 本 [%s | 位置: %.1f / %.1f / %.1f mm]', ...
                numel(items), src_desc, p.span_y_list(1), p.span_y_list(2), p.span_y_list(3))};
            if ~isempty(all_warnings)
                msg_lines = [msg_lines, all_warnings];
                set_status(msg_lines, true);
            else
                set_status(msg_lines, false);
            end
            ok = true;
        catch ME
            set_status({['[エラー] ', ME.message]}, true);
            if strcmp(fig.Visible, 'on')
                uialert(fig, ME.message, '計算エラー', 'Icon', 'error');
            end
        end
    end

    function report = run_export_pdf()
        report = [];
        if ~run_calculation()
            return;
        end
        try
            p = state.params;
            out_dir = fullfile(p.output_root_dir, regexprep(p.section_name, '[^a-zA-Z0-9_\-]', '_'));
            if ~exist(out_dir, 'dir')
                mkdir(out_dir);
            end

            do_pdf = strcmp(p.output_format, 'both') || strcmp(p.output_format, 'pdf');
            do_dxf = strcmp(p.output_format, 'both') || strcmp(p.output_format, 'dxf');

            report = struct();
            report.pdf_files    = {};
            report.pdf_files_a4 = {};
            report.pdf_files_a3 = {};
            report.csv_file     = '';
            report.dxf_report   = [];
            report.dxf_canceled = false;

            lines        = {};
            has_dxf_warn = false;

            % --- 1. PDF 出力（選択時のみ） ---
            if do_pdf
                pdf_opts = struct();
                pdf_opts.section_name      = p.section_name;
                pdf_opts.paper_size        = p.paper_size;
                pdf_opts.layout_mode       = p.layout_mode;
                pdf_opts.pack_on_sheet     = p.pack_on_sheet;
                pdf_opts.overlap_mm        = p.overlap_mm;
                pdf_opts.splice_overlap_mm = p.band_tail_mm;
                pdf_opts.band_tail_mm      = 35.0;
                pdf_opts.export_csv        = p.export_csv;

                pdf_rep = export_saibashi_pdf(state.items, out_dir, pdf_opts);
                report.pdf_files    = pdf_rep.pdf_files;
                report.pdf_files_a4 = pdf_rep.pdf_files_a4;
                report.pdf_files_a3 = pdf_rep.pdf_files_a3;
                report.csv_file     = pdf_rep.csv_file;
                report.summary      = pdf_rep.summary;

                if strcmpi(p.paper_size, 'both')
                    lines{end+1} = sprintf('1:1 実寸PDF出力完了: A4 (%d 枚) + A3 (%d 枚) -> %s', ...
                                           numel(report.pdf_files_a4), numel(report.pdf_files_a3), out_dir);
                else
                    lines{end+1} = sprintf('1:1 実寸PDF出力完了: %s (%d 枚) -> %s', ...
                                           upper(p.paper_size), numel(report.pdf_files), out_dir);
                end
            elseif p.export_csv && ~isempty(ui.tbl_summary.Data)
                % DXFのみモード時も CSV 出力が ON なら寸法一覧 CSV を書き出す
                csv_name = regexprep(char(p.section_name), '[^a-zA-Z0-9_\-]', '_');
                if isempty(csv_name), csv_name = 'saibashi'; end
                report.csv_file = fullfile(out_dir, sprintf('%s_cutting_list.csv', csv_name));
                writetable(ui.tbl_summary.Data, report.csv_file);
            end

            % --- 2. 2D DXF 出力（選択時のみ・1245×710 mm 切断限界チェック付き） ---
            if do_dxf
                dxf_dir  = fullfile(out_dir, 'DXF');
                dxf_opts = struct( ...
                    'section_name', p.section_name, ...
                    'overlap_mm',   p.overlap_mm, ...
                    'sheet_mode',   p.dxf_sheet_mode, ...
                    'sheet_w_mm',   p.dxf_sheet_w, ...
                    'sheet_h_mm',   p.dxf_sheet_h, ...
                    'dry_run',      true);
                dxf_chk = export_saibashi_dxf(state.items, dxf_dir, dxf_opts);

                do_write_dxf = true;
                if dxf_chk.exceeds_laser_limit
                    has_dxf_warn = true;
                    confirm_msg = sprintf([ ...
                        'DXFの印刷用紙サイズがレーザーカッターの切断範囲限界（横 1245 mm × 縦 710 mm）を超えています。\n\n' ...
                        '・出力用紙サイズ: 横 %.1f mm × 縦 %.1f mm\n' ...
                        '・超過内容: %s\n\n' ...
                        'このまま DXF データを出力しますか？'], ...
                        dxf_chk.overall_max_size_mm(1), dxf_chk.overall_max_size_mm(2), dxf_chk.laser_limit_msg);
                    if strcmp(fig.Visible, 'on')
                        ans_btn = uiconfirm(fig, confirm_msg, 'レーザーカッター切断範囲の警告・確認', ...
                            'Options',       {'そのままDXF出力', 'DXF出力をキャンセル'}, ...
                            'DefaultOption', 2, ...
                            'CancelOption',  2, ...
                            'Icon',          'warning');
                        if ~strcmp(ans_btn, 'そのままDXF出力')
                            do_write_dxf        = false;
                            report.dxf_canceled = true;
                            report.dxf_report   = dxf_chk;
                            lines{end+1} = sprintf( ...
                                '[DXF出力キャンセル] 印刷用紙 (横 %.1f × 縦 %.1f mm) がレーザーカッター切断限界 (1245 × 710 mm) を超過: %s', ...
                                dxf_chk.overall_max_size_mm(1), dxf_chk.overall_max_size_mm(2), dxf_chk.laser_limit_msg);
                        end
                    end
                end

                if do_write_dxf
                    dxf_opts.dry_run  = false;
                    report.dxf_report = export_saibashi_dxf(state.items, dxf_dir, dxf_opts);
                    if report.dxf_report.exceeds_laser_limit
                        lines{end+1} = sprintf( ...
                            '[警告付きDXF出力完了] %d ファイル (用紙 %.1f×%.1f mm > 1245×710 mm) -> %s', ...
                            numel(report.dxf_report.dxf_files), ...
                            report.dxf_report.overall_max_size_mm(1), report.dxf_report.overall_max_size_mm(2), ...
                            report.dxf_report.output_dir);
                    else
                        lines{end+1} = sprintf( ...
                            '2D DXF出力完了（Trotec Ruby対応 / 用紙 %.1f×%.1f mm）: %d ファイル -> %s', ...
                            report.dxf_report.sheet_size_mm(1), report.dxf_report.sheet_size_mm(2), ...
                            numel(report.dxf_report.dxf_files), report.dxf_report.output_dir);
                    end
                end
            end

            state.last_out_dir = out_dir;

            if ~isempty(report.csv_file)
                lines{end+1} = sprintf('寸法一覧CSV: %s', report.csv_file);
            end
            if do_pdf
                lines{end+1} = '※ PDF印刷時は必ず「実際のサイズ (100% / 拡大縮小なし)」を選択してください。';
            end
            set_status(lines, has_dxf_warn);
        catch ME
            set_status({['[出力エラー] ', ME.message]}, true);
            if strcmp(fig.Visible, 'on')
                uialert(fig, ME.message, '出力エラー', 'Icon', 'error');
            end
        end
    end

    function save_settings_json()
        p = read_ui_params();
        [fn, fp] = uiputfile({'*.json', '設定ファイル (*.json)'}, ...
                             '設定を保存', fullfile(state.base_dir, [p.section_name, '_config.json']));
        figure(fig);
        if isequal(fn, 0), return; end
        try
            json_str = jsonencode(p, 'PrettyPrint', true);
            fid = fopen(fullfile(fp, fn), 'w');
            c = onCleanup(@() fclose(fid));
            fwrite(fid, json_str, 'char');
            set_status({sprintf('設定を保存しました: %s', fullfile(fp, fn))}, false);
        catch ME
            set_status({['[保存エラー] ', ME.message]}, true);
        end
    end

    function load_settings_json()
        [fn, fp] = uigetfile({'*.json', '設定ファイル (*.json)'}, ...
                             '設定を読み込み', state.base_dir);
        figure(fig);
        if isequal(fn, 0), return; end
        try
            p = jsondecode(fileread(fullfile(fp, fn)));
            apply_ui_params(p);
            update_control_enable_state();
            run_calculation();
            set_status({sprintf('設定を読み込みました: %s', fullfile(fp, fn))}, false);
        catch ME
            set_status({['[読込エラー] ', ME.message]}, true);
        end
    end

    %% ===== パラメータ読み書き =====

    function p = read_ui_params()
        p = struct();
        p.source_mode       = ui.source_mode.Value;
        p.section_name      = strtrim(ui.section_name.Value);
        if isempty(p.section_name), p.section_name = 'SECTION_1'; end
        p.scr_path          = strtrim(ui.scr_path.Value);
        p.af_root_path      = strtrim(ui.af_root.Value);
        p.af_tip_path       = strtrim(ui.af_tip.Value);
        p.chord_root        = ui.chord_root.Value;
        p.chord_tip         = ui.chord_tip.Value;
        p.span_length       = ui.span_length.Value;
        p.span_y_list       = [ui.y1.Value, ui.y2.Value, ui.y3.Value];

        sides = {};
        if ui.chk_top.Value,    sides{end+1} = 'top';    end
        if ui.chk_bottom.Value, sides{end+1} = 'bottom'; end
        p.sides = sides;

        p.main_scr_mode     = ui.main_scr_mode.Value;
        p.main_laser_offset = ui.main_laser_offset.Value;
        p.rear_scr_mode     = ui.rear_scr_mode.Value;
        p.rear_laser_offset = ui.rear_laser_offset.Value;

        p.main_pos_c        = ui.main_pos_pct.Value / 100.0;
        p.rear_pos_c        = ui.rear_pos_pct.Value / 100.0;

        cfg = struct();
        cfg.D_main_x          = ui.D_main_x.Value;
        cfg.D_main_z          = ui.D_main_z.Value;
        cfg.main_pos_c        = p.main_pos_c;
        cfg.main_z_align      = ui.main_z_align.Value;
        cfg.main_z_offset     = ui.main_z_offset.Value;
        cfg.main_plank_t      = ui.main_plank_t.Value;
        cfg.D_rear            = ui.D_rear.Value;
        cfg.rear_pos_c        = p.rear_pos_c;
        cfg.rear_z_align      = ui.rear_z_align.Value;
        cfg.rear_z_offset     = ui.rear_z_offset.Value;
        cfg.rear_plank_t      = ui.rear_plank_t.Value;
        cfg.d_strut           = ui.d_strut.Value;
        cfg.t_strut           = ui.t_strut.Value;
        cfg.cut_reference     = ui.cut_reference.Value;
        cfg.tangent_clearance = ui.clearance.Value;
        p.base_cfg = cfg;

        p.auto_tilt         = ui.chk_auto_tilt.Value;
        p.miter_rear        = ui.chk_miter_rear.Value;
        p.miter_gap_mm      = ui.miter_gap.Value;
        p.skin_margin_mm    = ui.skin_margin.Value;
        p.min_strut_gap_mm  = ui.min_strut_gap.Value;
        p.paper_size        = ui.paper_size.Value;
        p.layout_mode       = ui.layout_mode.Value;
        p.overlap_mm        = ui.overlap_mm.Value;
        p.band_tail_mm      = ui.band_tail_mm.Value;
        p.pack_on_sheet     = ui.chk_pack.Value;
        p.output_format     = ui.output_format.Value;
        p.export_pdf        = strcmp(p.output_format, 'both') || strcmp(p.output_format, 'pdf');
        p.export_dxf        = strcmp(p.output_format, 'both') || strcmp(p.output_format, 'dxf');
        p.dxf_sheet_mode    = ui.dxf_sheet_mode.Value;
        p.dxf_sheet_w       = ui.dxf_sheet_w.Value;
        p.dxf_sheet_h       = ui.dxf_sheet_h.Value;
        p.export_csv        = ui.chk_csv.Value;
        p.output_root_dir   = strtrim(ui.output_dir.Value);
    end

    function apply_ui_params(p)
        if isfield(p, 'source_mode'),       ui.source_mode.Value       = p.source_mode; end
        if isfield(p, 'section_name'),      ui.section_name.Value      = p.section_name; end
        if isfield(p, 'scr_path'),          ui.scr_path.Value          = p.scr_path; end
        if isfield(p, 'af_root_path'),      ui.af_root.Value           = p.af_root_path; end
        if isfield(p, 'af_tip_path'),       ui.af_tip.Value            = p.af_tip_path; end
        if isfield(p, 'chord_root'),        ui.chord_root.Value        = p.chord_root; end
        if isfield(p, 'chord_tip'),         ui.chord_tip.Value         = p.chord_tip; end
        if isfield(p, 'span_length'),       ui.span_length.Value       = p.span_length; end
        if isfield(p, 'main_scr_mode'),     ui.main_scr_mode.Value     = p.main_scr_mode; end
        if isfield(p, 'main_laser_offset'), ui.main_laser_offset.Value = p.main_laser_offset; end
        if isfield(p, 'rear_scr_mode'),     ui.rear_scr_mode.Value     = p.rear_scr_mode; end
        if isfield(p, 'rear_laser_offset'), ui.rear_laser_offset.Value = p.rear_laser_offset; end
        if isfield(p, 'span_y_list') && numel(p.span_y_list) >= 3
            ui.y1.Value = p.span_y_list(1);
            ui.y2.Value = p.span_y_list(2);
            ui.y3.Value = p.span_y_list(3);
        end
        if isfield(p, 'sides')
            s_cell = p.sides;
            if ischar(s_cell) || isstring(s_cell), s_cell = cellstr(s_cell); end
            ui.chk_top.Value    = any(strcmpi(s_cell, 'top'));
            ui.chk_bottom.Value = any(strcmpi(s_cell, 'bottom'));
        end
        if isfield(p, 'base_cfg')
            c = p.base_cfg;
            if isfield(c, 'D_main_x'),          ui.D_main_x.Value      = c.D_main_x; end
            if isfield(c, 'D_main_z'),          ui.D_main_z.Value      = c.D_main_z; end
            if isfield(c, 'main_pos_c'),        ui.main_pos_pct.Value  = 100 * c.main_pos_c; end
            if isfield(c, 'main_z_align'),      ui.main_z_align.Value  = c.main_z_align; end
            if isfield(c, 'main_z_offset'),     ui.main_z_offset.Value = c.main_z_offset; end
            if isfield(c, 'main_plank_t'),      ui.main_plank_t.Value  = c.main_plank_t; end
            if isfield(c, 'D_rear'),            ui.D_rear.Value        = c.D_rear; end
            if isfield(c, 'rear_pos_c'),        ui.rear_pos_pct.Value  = 100 * c.rear_pos_c; end
            if isfield(c, 'rear_z_align'),      ui.rear_z_align.Value  = c.rear_z_align; end
            if isfield(c, 'rear_z_offset'),     ui.rear_z_offset.Value = c.rear_z_offset; end
            if isfield(c, 'rear_plank_t'),      ui.rear_plank_t.Value  = c.rear_plank_t; end
            if isfield(c, 'd_strut'),           ui.d_strut.Value       = c.d_strut; end
            if isfield(c, 't_strut'),           ui.t_strut.Value       = c.t_strut; end
            if isfield(c, 'cut_reference'),     ui.cut_reference.Value = c.cut_reference; end
            if isfield(c, 'tangent_clearance'), ui.clearance.Value     = c.tangent_clearance; end
        end
        if isfield(p, 'auto_tilt'),        ui.chk_auto_tilt.Value  = logical(p.auto_tilt); end
        if isfield(p, 'miter_rear'),       ui.chk_miter_rear.Value = logical(p.miter_rear); end
        if isfield(p, 'miter_gap_mm'),     ui.miter_gap.Value      = p.miter_gap_mm; end
        if isfield(p, 'skin_margin_mm'),   ui.skin_margin.Value    = p.skin_margin_mm; end
        if isfield(p, 'min_strut_gap_mm'), ui.min_strut_gap.Value  = p.min_strut_gap_mm; end
        if isfield(p, 'paper_size'),       ui.paper_size.Value     = p.paper_size; end
        if isfield(p, 'layout_mode'),      ui.layout_mode.Value    = p.layout_mode; end
        if isfield(p, 'overlap_mm'),       ui.overlap_mm.Value     = p.overlap_mm; end
        if isfield(p, 'band_tail_mm'),     ui.band_tail_mm.Value   = p.band_tail_mm; end
        if isfield(p, 'pack_on_sheet'),    ui.chk_pack.Value       = logical(p.pack_on_sheet); end
        if isfield(p, 'output_format')
            ui.output_format.Value = p.output_format;
        elseif isfield(p, 'export_dxf')
            if logical(p.export_dxf), ui.output_format.Value = 'both';
            else,                     ui.output_format.Value = 'pdf'; end
        end
        if isfield(p, 'dxf_sheet_mode'),   ui.dxf_sheet_mode.Value = p.dxf_sheet_mode; end
        if isfield(p, 'dxf_sheet_w'),      ui.dxf_sheet_w.Value    = p.dxf_sheet_w; end
        if isfield(p, 'dxf_sheet_h'),      ui.dxf_sheet_h.Value    = p.dxf_sheet_h; end
        if isfield(p, 'export_csv'),       ui.chk_csv.Value        = logical(p.export_csv); end
        if isfield(p, 'output_root_dir'),  ui.output_dir.Value     = p.output_root_dir; end
    end

    %% ===== 描画・テーブル更新関数群 =====

    function update_xz_tab()
        if isempty(state.preview_pairs), return; end
        p = state.params;

        x_lo_all = inf; x_hi_all = -inf;
        for k_rng = 1:3
            sec = state.preview_pairs{k_rng}{1}.wing_sec;
            if isfield(sec, 'outline_X')
                x_lo_all = min(x_lo_all, min(sec.outline_X));
                x_hi_all = max(x_hi_all, max(sec.outline_X));
            else
                x_lo_all = min(x_lo_all, 0);
                x_hi_all = max(x_hi_all, sec.chord);
            end
        end
        pad_x = 0.04 * (x_hi_all - x_lo_all);

        for k_xz = 1:3
            ax = ui.ax_xz(k_xz);
            cla(ax);
            hold(ax, 'on');
            grid(ax, 'on');
            res_list = state.preview_pairs{k_xz};
            chk_k    = state.checks_per_pos{k_xz};
            draw_xz_on_axes(ax, res_list, chk_k);
            axis(ax, 'equal');
            xlim(ax, [x_lo_all - pad_x, x_hi_all + pad_x]);

            sec = res_list{1}.wing_sec;
            if isfield(sec, 'outline_Z')
                z_lo = min(sec.outline_Z) - 18;
                z_hi = max(sec.outline_Z) + 18;
            else
                z_lo = min(sec.Z_lower) - 20;
                z_hi = max(sec.Z_upper) + 20;
            end
            ylim(ax, [z_lo, z_hi]);

            len_strs = cellfun(@(r) sprintf('%s: L=%.1f(%s)', upper(r.tangent_side), r.L_total_max, r.airfoil_check.status_text), ...
                               res_list, 'UniformOutput', false);
            gap_str = '';
            if ~isnan(chk_k.strut_gap_mm)
                gap_str = sprintf(' | 菜箸隙間=%.2fmm', chk_k.strut_gap_mm);
            end
            extra_ref = '';
            if isfield(sec, 'ref_rib_text')
                extra_ref = sprintf(' [%s]', sec.ref_rib_text);
            end
            pos_lbl = sprintf('位置%d', k_xz);
            if isfield(state, 'pos_labels') && numel(state.pos_labels) >= k_xz
                pos_lbl = state.pos_labels{k_xz};
            end
            title(ax, sprintf('%s: y=%.0f mm%s | %s%s', ...
                  pos_lbl, p.span_y_list(k_xz), extra_ref, strjoin(len_strs, ', '), gap_str), ...
                  'FontSize', 9.2, 'Interpreter', 'none');
            ylabel(ax, 'Z [mm]');
            if k_xz == 3
                xlabel(ax, 'X (Chord) [mm]');
            end
        end
    end

    function configure_3d_axes(ax)
        % 拡大しても消えず、MATLAB標準の高速3D回転・パンがそのまま使える設定
        ax.Clipping      = 'off';
        ax.ClippingStyle = 'rectangle';
        ax.Projection    = 'orthographic';
        enableDefaultInteractivity(ax);
        try
            ax.InteractionOptions.RotateSupported   = 'on';
            ax.InteractionOptions.PanSupported      = 'on';
            ax.InteractionOptions.ZoomSupported     = 'off'; % 既定のクリッピング誘発ズームのみ無効化
            ax.InteractionOptions.DatatipsSupported = 'off';
            ax.InteractionOptions.BrushSupported    = 'off';
        catch
        end
        try
            axtoolbar(ax, {'rotate', 'pan', 'restoreview'});
        catch
        end
    end

    function on_tab_changed()
        if ui.tab_group.SelectedTab == ui.tab_3d && state.needs_3d_refresh
            drawnow;
            update_3d_tab();
        end
    end

    function tf = is_cursor_in_3d_area()
        tf = false;
        if ui.tab_group.SelectedTab ~= ui.tab_3d
            return;
        end
        cp = fig.CurrentPoint;
        try
            pos_tg = getpixelposition(ui.tab_group, true);
            tf = (cp(1) >= pos_tg(1)) && (cp(1) <= pos_tg(1) + pos_tg(3)) && ...
                 (cp(2) >= pos_tg(2)) && (cp(2) <= pos_tg(2) + pos_tg(4) - 62);
            return;
        catch
        end
        fig_pos = fig.Position;
        tf = (cp(1) >= 485) && (cp(1) <= fig_pos(3) - 10) && ...
             (cp(2) >= 295) && (cp(2) <= fig_pos(4) - 70);
    end

    function zoom_3d(scale_factor)
        ax = ui.ax_3d;
        cur_va = ax.CameraViewAngle;
        new_va = min(85.0, max(0.3, cur_va * scale_factor));
        ax.CameraViewAngleMode = 'manual';
        ax.CameraViewAngle     = new_va;
    end

    function on_window_scroll(evt)
        % タブ2 (3Dアセンブリ) 上でのホイール操作を望遠ズーム (CameraViewAngle) に割り当て
        if ~is_cursor_in_3d_area()
            return;
        end
        if evt.VerticalScrollCount < 0
            zoom_3d(1 / 1.18); % ズームイン（拡大）
        else
            zoom_3d(1.18);     % ズームアウト（縮小）
        end
    end

    function update_3d_tab()
        if isempty(state.preview_pairs), return; end
        state.needs_3d_refresh = false;
        mode_val   = ui.dd_3d_pos.Value;
        show_af    = ui.chk_3d_airfoil.Value;
        p          = state.params;
        ax         = ui.ax_3d;
        cla(ax);
        hold(ax, 'on');
        grid(ax, 'on');

        % クリッピング無効＋平行投影＋標準3D回転/パン設定を毎回保証
        configure_3d_axes(ax);
        ax.CameraViewAngleMode = 'auto';
        ax.CameraTargetMode    = 'auto';
        ax.CameraPositionMode  = 'auto';
        ax.CameraUpVectorMode  = 'auto';
        ax.XLimMode            = 'auto';
        ax.YLimMode            = 'auto';
        ax.ZLimMode            = 'auto';

        if mode_val == 0
            % --- 区間全体表示（全リブ並び + 主桁 + リアスパー + 3か所の菜箸） ---
            [y_stations, main_list, rear_list, all_ribs_3d] = build_section_loft_data(p, state);

            % 1. 主桁（区間貫通 楕円柱ロフト）
            draw_loft_ellipse_3d(ax, y_stations, main_list, [0.28, 0.32, 0.40], 0.48);

            % 2. リアスパー（区間貫通 円柱ロフト：テーパー・ねじり下げに追従）
            draw_loft_ellipse_3d(ax, y_stations, rear_list, [0.22, 0.45, 0.68], 0.58);

            % 3. 区間内の全リブをすべて実寸スパン位置に並べて描画
            if show_af && ~isempty(all_ribs_3d)
                for r_i = 1:numel(all_ribs_3d)
                    draw_airfoil_3d_section(ax, all_ribs_3d{r_i}.sec, all_ribs_3d{r_i}.y, ...
                                            [0.42, 0.48, 0.58], 0.05, 0.9);
                end
            end

            % 4. 3か所それぞれの菜箸位置の翼断面（強調）＋上下菜箸を配置
            for k_pos = 1:3
                y_k      = p.span_y_list(k_pos);
                res_list = state.preview_pairs{k_pos};
                res0     = res_list{1};

                if show_af && ~isempty(res0.wing_sec)
                    draw_airfoil_3d_section(ax, res0.wing_sec, y_k, [0.10, 0.22, 0.50], 0.14, 1.5);
                end
                draw_struts_3d_at_y(ax, res_list, y_k);

                pos_lbl = sprintf('Pos%d', k_pos);
                if isfield(state, 'pos_labels') && numel(state.pos_labels) >= k_pos
                    pos_lbl = state.pos_labels{k_pos};
                end
                z_lbl = res0.main.C(2) + res0.main.b + 30;
                text(ax, res0.main.C(1), y_k, z_lbl, ...
                     sprintf('%s (y=%.0f)', pos_lbl, y_k), ...
                     'FontSize', 8.5, 'FontWeight', 'bold', 'Color', [0.10, 0.20, 0.45], ...
                     'Interpreter', 'none', 'HorizontalAlignment', 'center');
            end

            axis(ax, 'equal');
            axis(ax, 'vis3d');
            view(ax, 38, 22);
            title(ax, sprintf('%s 区間全体 3D（全%dリブ + 菜箸3か所: y=%.0f / %.0f / %.0f mm）', ...
                  p.section_name, numel(all_ribs_3d), p.span_y_list(1), p.span_y_list(2), p.span_y_list(3)), ...
                  'Interpreter', 'none', 'FontSize', 9.8);
        else
            % --- 単一位置の拡大表示 ---
            idx      = mode_val;
            res_list = state.preview_pairs{idx};
            res0     = res_list{1};
            span_vis = max(140, 3.0 * max(res0.main.a, res0.main.b));
            tilt_deg = 0;
            if isfield(res0.main, 'tilt_deg'), tilt_deg = res0.main.tilt_deg; end

            draw_cyl_3d(ax, res0.main.C, res0.main.a, res0.main.b, tilt_deg, -span_vis/2, span_vis/2, [0.28, 0.32, 0.40], 0.48);
            draw_cyl_3d(ax, res0.rear.C, res0.rear.R, res0.rear.R, 0,        -span_vis/2, span_vis/2, [0.22, 0.45, 0.68], 0.55);

            if show_af && ~isempty(res0.wing_sec)
                draw_airfoil_3d_section(ax, res0.wing_sec, 0, [0.18, 0.28, 0.45], 0.10, 1.5);
            end
            draw_struts_3d_at_y(ax, res_list, 0);

            axis(ax, 'equal');
            axis(ax, 'vis3d');
            view(ax, 32, 22);
            title(ax, ui.dd_3d_pos.Items{idx + 1}, 'Interpreter', 'none', 'FontSize', 10);
        end

        % すべての子グラフィックス要素にも Clipping='off' を徹底（拡大時の消失を完全防止）
        ch = allchild(ax);
        for c_i = 1:numel(ch)
            if isprop(ch(c_i), 'Clipping')
                ch(c_i).Clipping = 'off';
            end
        end

        xlabel(ax, 'X (Chord) [mm]');
        ylabel(ax, 'Y (Span) [mm]');
        zlabel(ax, 'Z (Up) [mm]');
    end

    function update_unfold_tab()
        if isempty(state.items), return; end
        idx = ui.dd_uf_item.Value;
        if isempty(idx) || idx < 1 || idx > numel(state.items), idx = 1; end
        it  = state.items{idx};
        res = it.res;
        ov  = ui.overlap_mm.Value;
        circ = res.circumference;

        ax = ui.ax_uf;
        cla(ax);
        hold(ax, 'on');
        grid(ax, 'on');

        n_ov = max(20, round(ov / max(circ, 1e-6) * numel(res.phi)));
        y_base = res.y_circ + circ/2;
        if ov > 0
            y_ov = linspace(circ, circ + ov, n_ov + 1); y_ov = y_ov(2:end);
            y_ext = [y_base, y_ov];
            phi_ov = (y_ov - circ/2) / res.r_out;
            phi_wr = mod(phi_ov + pi, 2*pi) - pi;
            wm_ext = [res.w_main, interp1(res.phi, res.w_main, phi_wr, 'linear')];
            wr_ext = [res.w_rear, interp1(res.phi, res.w_rear, phi_wr, 'linear')];
        else
            y_ext = y_base; wm_ext = res.w_main; wr_ext = res.w_rear;
        end

        xm = wm_ext - res.w_main_min;
        xr = wr_ext - res.w_main_min;

        patch(ax, [xm, fliplr(xr)], [y_ext, fliplr(y_ext)], [0.93, 0.96, 1.00], 'EdgeColor', 'none');
        plot(ax, xm, y_ext, 'k-', 'LineWidth', 1.8);
        plot(ax, xr, y_ext, 'k-', 'LineWidth', 1.8);
        plot(ax, [xm(1), xr(1)], [0, 0], 'k-', 'LineWidth', 0.9);
        plot(ax, [xm(end), xr(end)], [circ + ov, circ + ov], 'k-', 'LineWidth', 0.9);
        plot(ax, [0, res.L_total_max], [circ/2, circ/2], 'r-.', 'LineWidth', 1.1);
        if ov > 0
            plot(ax, [0, res.L_total_max], [circ, circ], 'b--', 'LineWidth', 0.9);
        end

        axis(ax, 'equal');
        xlabel(ax, '菜箸 軸方向位置 [mm]（左: 主桁側 / 右: リアスパー側）');
        ylabel(ax, '円周方向展開 [mm]');
        title(ax, sprintf('%s  |  全長 L_max = %.2f mm  |  円周長 = %.2f mm  |  えぐり深さ(主桁/リア) = %.2f / %.2f mm', ...
              it.label, res.L_total_max, circ, res.depth_main, res.depth_rear), ...
              'Interpreter', 'none', 'FontSize', 10);
    end

    function update_summary_table()
        n = numel(state.items);
        Label       = cell(n, 1);
        Side        = cell(n, 1);
        Span_y_mm   = zeros(n, 1);
        L_max_mm    = zeros(n, 1);
        Depth_Main  = zeros(n, 1);
        Depth_Rear  = zeros(n, 1);
        TiltAdj_deg = zeros(n, 1);
        SkinClr_mm  = nan(n, 1);
        StrutGap_mm = nan(n, 1);
        Status      = cell(n, 1);

        for i = 1:n
            it = state.items{i};
            r  = it.res;
            Label{i}       = it.label;
            Side{i}        = upper(r.tangent_side);
            Span_y_mm(i)   = round(it.span_y, 1);
            L_max_mm(i)    = round(r.L_total_max, 2);
            Depth_Main(i)  = round(r.depth_main, 2);
            Depth_Rear(i)  = round(r.depth_rear, 2);
            TiltAdj_deg(i) = round(r.tilt_adjust.delta_angle_deg, 2);
            SkinClr_mm(i)  = round(r.airfoil_check.min_clearance, 2);
            StrutGap_mm(i) = round(r.strut_gap_mm, 2);
            Status{i}      = r.airfoil_check.status_text;
        end

        ui.tbl_summary.Data = table(Label, Side, Span_y_mm, L_max_mm, ...
            Depth_Main, Depth_Rear, TiltAdj_deg, SkinClr_mm, StrutGap_mm, Status);
        ui.tbl_summary.ColumnWidth = {145, 58, 66, 74, 72, 72, 72, 72, 72, 130};
    end

    function set_status(lines, is_warn)
        ui.status_box.Value = lines;
        if is_warn
            ui.status_box.FontColor = [0.75, 0.12, 0.10];
        else
            ui.status_box.FontColor = [0.10, 0.25, 0.18];
        end
    end
end

%% ===== 描画補助: XZ断面 =====
function draw_xz_on_axes(ax, res_list, chk)
    res0 = res_list{1};
    th   = linspace(0, 2*pi, 180);

    if ~isempty(res0.wing_sec)
        sec = res0.wing_sec;
        if isfield(sec, 'outline_X')
            plot(ax, sec.outline_X, sec.outline_Z, '-', 'Color', [0.22, 0.22, 0.22], 'LineWidth', 1.3);
        elseif isfield(sec, 'X')
            plot(ax, sec.X, sec.Z_upper, '-', 'Color', [0.22, 0.22, 0.22], 'LineWidth', 1.3);
            plot(ax, sec.X, sec.Z_lower, '-', 'Color', [0.22, 0.22, 0.22], 'LineWidth', 1.3);
            plot(ax, [0, sec.chord], [0, 0], ':', 'Color', [0.72, 0.72, 0.72], 'LineWidth', 0.8);
        end
    end

    % 主桁（傾き楕円）
    C1 = res0.main.C; a1 = res0.main.a; b1 = res0.main.b;
    tilt_deg = 0;
    if isfield(res0.main, 'tilt_deg'), tilt_deg = res0.main.tilt_deg; end
    ca = cosd(tilt_deg); sa = sind(tilt_deg);
    ex = a1*cos(th); ez = b1*sin(th);
    patch(ax, C1(1) + ca*ex - sa*ez, C1(2) + sa*ex + ca*ez, [0.85, 0.87, 0.92], ...
          'EdgeColor', [0.2, 0.25, 0.35], 'LineWidth', 1.4, 'FaceAlpha', 0.65);
    plot(ax, C1(1), C1(2), 'k+', 'MarkerSize', 5);

    % リアスパー（円）
    C2 = res0.rear.C; R2 = res0.rear.R;
    patch(ax, C2(1) + R2*cos(th), C2(2) + R2*sin(th), [0.80, 0.88, 0.96], ...
          'EdgeColor', [0.15, 0.35, 0.60], 'LineWidth', 1.4, 'FaceAlpha', 0.65);
    plot(ax, C2(1), C2(2), 'k+', 'MarkerSize', 5);

    % 各菜箸＋共通外接線
    cols = {[0.95, 0.65, 0.20], [0.25, 0.72, 0.55]};
    for k = 1:numel(res_list)
        r = res_list{k};
        f = r.frame;
        col = cols{mod(k-1, numel(cols)) + 1};

        idx_half = (r.phi >= 0);
        xm = r.X_main_3d(1, idx_half); zm = r.X_main_3d(3, idx_half);
        xr = r.X_rear_3d(1, idx_half); zr = r.X_rear_3d(3, idx_half);
        patch(ax, [xm, fliplr(xr)], [zm, fliplr(zr)], col, 'EdgeColor', 'none', 'FaceAlpha', 0.80);

        p_out_1 = f.Q1 + r.r_out * f.e_u + r.w_main_ref * f.e_w;
        p_out_2 = f.Q1 + r.r_out * f.e_u + r.w_rear_ref * f.e_w;
        w_in_1  = interp1(r.phi, r.w_main, pi, 'linear');
        w_in_2  = interp1(r.phi, r.w_rear, pi, 'linear');
        p_in_1  = f.Q1 - r.r_out * f.e_u + w_in_1 * f.e_w;
        p_in_2  = f.Q1 - r.r_out * f.e_u + w_in_2 * f.e_w;

        plot(ax, [p_out_1(1), p_out_2(1)], [p_out_1(3), p_out_2(3)], 'r-', 'LineWidth', 1.6);
        plot(ax, [p_in_1(1), p_in_2(1)],   [p_in_1(3), p_in_2(3)],   'k-', 'LineWidth', 0.9);
        plot(ax, xm, zm, 'k-', 'LineWidth', 1.2);
        plot(ax, xr, zr, 'k-', 'LineWidth', 1.2);

        T1 = r.tangent.T1; T2 = r.tangent.T2; tv = r.tangent.t;
        pt1 = T1 - 18*tv; pt2 = T2 + 18*tv;
        plot(ax, [pt1(1), pt2(1)], [pt1(2), pt2(2)], 'm--', 'LineWidth', 1.2);

        if nargin >= 3 && ~isempty(chk) && chk.items(k).is_outside
            wp = chk.items(k).worst_pt;
            plot(ax, wp(1), wp(2), 'rx', 'MarkerSize', 9, 'LineWidth', 2.0);
        end
    end

    if nargin >= 3 && ~isempty(chk) && isfield(chk, 'miter_info') && chk.miter_info.applied
        O_int = chk.miter_info.O_int;
        u_mid = chk.miter_info.u_mid;
        p_m1  = O_int - (res0.rear.R + 65) * u_mid;
        p_m2  = O_int + 10 * u_mid;
        plot(ax, [p_m1(1), p_m2(1)], [p_m1(2), p_m2(2)], '-.', 'Color', [0.05, 0.35, 0.85], 'LineWidth', 1.3);
    end

    if nargin >= 3 && ~isempty(chk) && chk.is_strut_collision && all(~isnan(chk.strut_gap_pt))
        gp = chk.strut_gap_pt;
        plot(ax, gp(1), gp(2), 'ro', 'MarkerSize', 8, 'LineWidth', 1.8);
    end
end

%% ===== 描画補助: 3D傾き楕円柱（単断面引き伸ばし） =====
function draw_cyl_3d(ax, C_xz, a, b, tilt_deg, y_min, y_max, color_rgb, alpha_val)
    th = linspace(0, 2*pi, 56);
    yv = linspace(y_min, y_max, 6);
    [TH, YY] = meshgrid(th, yv);
    ca = cosd(tilt_deg); sa = sind(tilt_deg);
    ex = a * cos(TH); ez = b * sin(TH);
    XX = C_xz(1) + ca*ex - sa*ez;
    ZZ = C_xz(2) + sa*ex + ca*ez;
    surf(ax, XX, YY, ZZ, 'FaceColor', color_rgb, 'EdgeColor', 'none', 'FaceAlpha', alpha_val);
end

%% ===== 描画補助: 区間全体の主桁・リアスパー ロフト＆全リブデータ生成 =====
function [y_stations, main_list, rear_list, all_ribs_3d] = build_section_loft_data(p, state)
    if strcmp(p.source_mode, 'scr') && ~isempty(state.scr_cache)
        scr = state.scr_cache;
        n_r = scr.n_ribs;
        y_stations  = [scr.ribs.span_y];
        main_list   = repmat(struct('C', [0;0], 'a', 1, 'b', 1, 'tilt_deg', 0), 1, n_r);
        rear_list   = repmat(struct('C', [0;0], 'a', 1, 'b', 1, 'tilt_deg', 0), 1, n_r);
        all_ribs_3d = cell(1, n_r);
        for i = 1:n_r
            rb = scr.ribs(i);
            if strcmp(p.main_scr_mode, 'scr_offset')
                Dx_u = rb.main.Dx_hole + p.main_laser_offset;
                Dz_u = rb.main.Dz_hole + p.main_laser_offset;
            else
                Dx_u = p.base_cfg.D_main_x;
                Dz_u = p.base_cfg.D_main_z;
            end
            if strcmp(p.rear_scr_mode, 'override')
                Dr_u = p.base_cfg.D_rear;
            else
                Dr_u = rb.rear.D_hole + p.rear_laser_offset;
            end
            main_list(i)   = struct('C', rb.main.C, 'a', Dx_u/2, 'b', Dz_u/2, 'tilt_deg', rb.main.tilt_deg);
            rear_list(i)   = struct('C', rb.rear.C, 'a', Dr_u/2, 'b', Dr_u/2, 'tilt_deg', 0);
            all_ribs_3d{i} = struct('y', rb.span_y, 'sec', rb);
        end
    else
        % DATモード: 翼根(0)〜翼端(span_length) を等間隔 11 枚のリブで生成
        af_root = load_airfoil_dat(p.af_root_path);
        af_tip  = load_airfoil_dat(p.af_tip_path);
        y_stations  = linspace(0, p.span_length, 11);
        n_r         = numel(y_stations);
        main_list   = repmat(struct('C', [0;0], 'a', 1, 'b', 1, 'tilt_deg', 0), 1, n_r);
        rear_list   = repmat(struct('C', [0;0], 'a', 1, 'b', 1, 'tilt_deg', 0), 1, n_r);
        all_ribs_3d = cell(1, n_r);
        for i = 1:n_r
            eta  = y_stations(i) / p.span_length;
            wsec = interpolate_wing_section(af_root, af_tip, p.chord_root, p.chord_tip, eta);
            cfg_t = p.base_cfg;
            cfg_t.wing_sec     = wsec;
            cfg_t.tangent_side = 'top';
            cfg_t.num_points   = 19;
            rt = compute_saibashi_intersection(cfg_t);
            main_list(i)   = struct('C', rt.main.C, 'a', rt.main.a, 'b', rt.main.b, 'tilt_deg', 0);
            rear_list(i)   = struct('C', rt.rear.C, 'a', rt.rear.R, 'b', rt.rear.R, 'tilt_deg', 0);
            all_ribs_3d{i} = struct('y', y_stations(i), 'sec', wsec);
        end
    end
end

%% ===== 描画補助: 複数断面を結ぶ3Dロフト楕円柱 =====
function draw_loft_ellipse_3d(ax, y_stations, sec_list, color_rgb, alpha_val)
    n_y  = numel(y_stations);
    n_th = 48;
    th   = linspace(0, 2*pi, n_th);
    XX = zeros(n_y, n_th);
    YY = zeros(n_y, n_th);
    ZZ = zeros(n_y, n_th);
    for i = 1:n_y
        s  = sec_list(i);
        ca = cosd(s.tilt_deg); sa = sind(s.tilt_deg);
        ex = s.a * cos(th);    ez = s.b * sin(th);
        XX(i, :) = s.C(1) + ca*ex - sa*ez;
        YY(i, :) = y_stations(i);
        ZZ(i, :) = s.C(2) + sa*ex + ca*ez;
    end
    surf(ax, XX, YY, ZZ, 'FaceColor', color_rgb, 'EdgeColor', 'none', 'FaceAlpha', alpha_val);
end

%% ===== 描画補助: 任意スパン位置 Y での3D翼型断面描画 =====
function draw_airfoil_3d_section(ax, sec, y_pos, edge_col, face_alpha, line_w)
    if isfield(sec, 'outline_X') && isfield(sec, 'outline_Z')
        px = sec.outline_X(:).';
        pz = sec.outline_Z(:).';
    elseif isfield(sec, 'X') && isfield(sec, 'Z_upper')
        px = [sec.X(:).', fliplr(sec.X(:).')];
        pz = [sec.Z_upper(:).', fliplr(sec.Z_lower(:).')];
    else
        return;
    end
    py = repmat(y_pos, size(px));
    if face_alpha > 0
        patch(ax, px, py, pz, [0.75, 0.85, 0.96], ...
              'EdgeColor', edge_col, 'LineWidth', line_w, 'FaceAlpha', face_alpha);
    else
        plot3(ax, px, py, pz, '-', 'Color', edge_col, 'LineWidth', line_w);
    end
end

%% ===== 描画補助: 任意スパン位置 Y に上下菜箸の3Dサーフェスを配置 =====
function draw_struts_3d_at_y(ax, res_list, y_offset)
    cols = {[0.95, 0.65, 0.20], [0.25, 0.72, 0.55]};
    for k_3d = 1:numel(res_list)
        r = res_list{k_3d};
        f = r.frame;
        col = cols{mod(k_3d-1, numel(cols)) + 1};

        % 描画高速化のため円周方向は 48 点に間引きつつ正確に描画
        idx_phi = unique(round(linspace(1, numel(r.phi), 49)));
        N_phi   = numel(idx_phi);
        N_w     = 8;
        Xs = zeros(N_w, N_phi); Ys = zeros(N_w, N_phi); Zs = zeros(N_w, N_phi);
        for j = 1:N_phi
            ip  = idx_phi(j);
            rad = r.r_out * (cos(r.phi(ip))*f.e_u + sin(r.phi(ip))*f.e_v);
            wv  = linspace(r.w_main(ip), r.w_rear(ip), N_w);
            for ii = 1:N_w
                pt = f.Q1 + rad + wv(ii)*f.e_w;
                Xs(ii,j) = pt(1);
                Ys(ii,j) = pt(2) + y_offset;
                Zs(ii,j) = pt(3);
            end
        end
        surf(ax, Xs, Ys, Zs, 'FaceColor', col, 'EdgeColor', 'none', 'FaceAlpha', 0.94);
        plot3(ax, r.X_main_3d(1,:), r.X_main_3d(2,:) + y_offset, r.X_main_3d(3,:), 'k-', 'LineWidth', 1.4);
        plot3(ax, r.X_rear_3d(1,:), r.X_rear_3d(2,:) + y_offset, r.X_rear_3d(3,:), 'k-', 'LineWidth', 1.4);

        p1 = f.Q1 + r.r_out*f.e_u + r.w_main_ref*f.e_w;
        p2 = f.Q1 + r.r_out*f.e_u + r.w_rear_ref*f.e_w;
        plot3(ax, [p1(1), p2(1)], [p1(2) + y_offset, p2(2) + y_offset], [p1(3), p2(3)], 'r-', 'LineWidth', 1.8);
    end
end

%% ===== ユーティリティ =====
function s = bool2onoff(tf)
    if tf, s = 'on'; else, s = 'off'; end
end

function set_vis(handles, tf)
    v = bool2onoff(tf);
    for idx = 1:numel(handles)
        handles{idx}.Visible = v;
    end
end

function name = get_basename(fp)
    fp_clean = regexprep(fp, '[/\\]+$', '');
    [~, f, e] = fileparts(fp_clean);
    name = [f, e];
end

function labels = get_span_position_labels(span_y_list)
    n = numel(span_y_list);
    labels = cell(1, n);
    [~, ord] = sort(span_y_list, 'ascend');
    if n == 3
        rank_names = {'翼根側', '中央', '翼端側'};
        for r = 1:3
            labels{ord(r)} = rank_names{r};
        end
    elseif n == 2
        labels{ord(1)} = '翼根側';
        labels{ord(2)} = '翼端側';
    elseif n == 1
        labels{1} = '中央';
    else
        for r = 1:n
            if r == 1
                labels{ord(r)} = '翼根側';
            elseif r == n
                labels{ord(r)} = '翼端側';
            else
                labels{ord(r)} = sprintf('中央%d', r - 1);
            end
        end
    end
end
