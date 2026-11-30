%% 菜箸（楕円主桁―円リアスパー接続部材）切断用マスター 区間一括生成スクリプト
%
% 【特徴】
%   - 主桁は部分積層による「楕円断面（Dx x Dz）」、リアスパーは「円断面（D_rear）」の定断面パイプ
%   - テーパー・斜めトラスなし（翼弦断面 XZ 面内に直交配置）
%   - 区間ごとの翼根・翼端の翼型(.dat)とコード長から、任意スパン位置の翼型を線形補間
%   - 主桁（楕円）とリアスパー（円）の共通外接線が菜箸の一番外側（最長端）となるよう自動配置
%   - 1区間内の複数スパン位置（各リブ位置）× 上側/下側を一括計算し、
%     1:1 実寸展開型紙（PDF）と切り出し寸法一覧（CSV）を出力
%
% 【使い方】
%   1. 下の「1. 区間・翼型・部材パラメータ」を実際の設計値に書き換えます。
%   2. スクリプトを実行すると、output/ フォルダに実寸PDFと寸法CSVが出力され、
%      翼型を重ねた断面・3Dプレビューが表示されます。

clear; clc; close all;
base_dir = fileparts(mfilename('fullpath'));

%% ===== 1. 区間・翼型・部材パラメータ（ここを編集してください） =====

% --- 区間名と翼型ファイル（Selig / Lednicer 形式 .dat 自動判別） ---
section_name     = 'SECTION_1';
airfoil_root_dat = fullfile(base_dir, 'airfoils', 'sample_root.dat');
airfoil_tip_dat  = fullfile(base_dir, 'airfoils', 'sample_tip.dat');

% --- 区間の平面形（線形補間） [mm] ---
chord_root  = 980.0;   % 翼根コード長 [mm]
chord_tip   = 760.0;   % 翼端コード長 [mm]
span_length = 2000.0;  % この区間のスパン長 [mm]

% 菜箸を製作するスパン位置（翼根側からの距離 [mm] を3か所指定: 0 〜 span_length の範囲）
span_y_list = [400, 1000, 1600];

% 出力する菜箸の面: {'top'}（上側のみ）, {'bottom'}（下側のみ）, {'top', 'bottom'}（上下両方）
sides_to_generate = {'top', 'bottom'};

% --- 主桁（楕円断面・定断面） [mm] ---
base_cfg = struct();
base_cfg.D_main_x      = 78.0;   % 主桁 横外径（弦方向） [mm]
base_cfg.D_main_z      = 88.0;   % 主桁 縦外径（翼厚方向：部分積層で縦長楕円） [mm]
base_cfg.main_pos_c    = 0.30;   % 主桁の弦方向位置（前縁からの比: 30%c = 0.30）
base_cfg.main_z_align  = 'mid';  % 上下基準: 'mid'（翼厚中央）, 'upper'（上面接）, 'lower'（下面接）, 'chord'
base_cfg.main_z_offset = 0.0;    % 主桁中心のZ微調整オフセット [mm]
base_cfg.main_plank_t  = 0.0;    % 'upper'/'lower' 時のプランク厚逃げ量 [mm]

% --- リアスパー（円断面・定断面） [mm] ---
base_cfg.D_rear        = 22.0;   % リアスパー外径 [mm]
base_cfg.rear_pos_c    = 0.72;   % リアスパーの弦方向位置（前縁からの比: 72%c = 0.72）
base_cfg.rear_z_align  = 'mid';  % 上下基準: 'mid'（翼厚中央）, 'upper', 'lower', 'chord'
base_cfg.rear_z_offset = 0.0;    % リアスパー中心のZ微調整オフセット [mm]
base_cfg.rear_plank_t  = 0.0;    % 'upper'/'lower' 時のプランク厚逃げ量 [mm]

% --- 菜箸（円筒パイプ）＆翼型飛び出し自動調整 [mm] ---
base_cfg.d_strut           = 12.0;    % 菜箸の外径 [mm]
base_cfg.t_strut           = 0.5;     % 菜箸の肉厚 [mm]（cut_reference = 'inner' 時に使用）
base_cfg.cut_reference     = 'outer'; % 'outer'（外周面基準）または 'inner'（内周面基準）
base_cfg.tangent_clearance = 0.0;     % 共通外接線から内側への追加クリアランス [mm]（ぴったりなら 0）

chk_opts = struct();
chk_opts.auto_adjust             = true;  % true: 翼型はみ出し時に傾きを自動調整
chk_opts.miter_rear_interference = true;  % true: リアスパー側で菜箸同士が干渉したら双方を削って回避
chk_opts.miter_gap_mm            = 0.0;   % 双方削り時の突き合わせ隙間 [mm]（ピタッと当てるなら 0）
chk_opts.skin_margin_mm          = 0.0;   % 翼型内壁からの必要余裕 [mm]
chk_opts.min_strut_gap_mm        = 1.0;   % miter_rear_interference=false 時の最小確保隙間 [mm]

% --- PDF出力オプション（A4 & A3 二通り、長辺方向=菜箸長手方向、自動つなぎ合わせ分割） ---
pdf_opts = struct();
pdf_opts.section_name      = section_name;
pdf_opts.paper_size        = 'both';      % 'both'（A4横とA3横の両方）, 'A4', 'A3'
pdf_opts.layout_mode       = 'auto_tile'; % 'auto_tile'（収まれば一体・超えればつなぎ合わせ分割）, 'ends_only'
pdf_opts.pack_on_sheet     = true;        % true: 1ページに複数本/複数パート詰めて節約印刷
pdf_opts.overlap_mm        = 10.0;        % 円周方向巻き付けのりしろ幅 [mm]
pdf_opts.splice_overlap_mm = 15.0;        % 長手方向つなぎ合わせ分割時の継ぎ代 [mm]
pdf_opts.export_csv        = true;        % 寸法一覧CSVを同時出力
pdf_opts.export_dxf        = true;        % 2D DXF（外形線のみ・点線なし）を同時出力

output_dir = fullfile(base_dir, 'output', section_name);

%% ===== 2. 入力チェックと翼型データの読み込み =====
validateattributes(span_y_list, {'numeric'}, {'vector', 'numel', 3, '>=', 0, '<=', span_length}, ...
    mfilename, 'span_y_list（翼根からの距離 [mm] 3か所）');

af_root = load_airfoil_dat(airfoil_root_dat);
af_tip  = load_airfoil_dat(airfoil_tip_dat);
fprintf('翼型読み込み完了: Root=%s, Tip=%s\n', af_root.name, af_tip.name);
fprintf('菜箸配置位置（翼根からの距離）: %.1f mm, %.1f mm, %.1f mm\n', ...
    span_y_list(1), span_y_list(2), span_y_list(3));

%% ===== 3. 区間内の全スパン位置 × 上下を一括計算 =====
items = {};
preview_pairs = cell(numel(span_y_list), 1);

% スパン位置の昇順に 翼根側・中央・翼端側 を割り当て
[~, y_ord] = sort(span_y_list, 'ascend');
pos_labels = cell(1, numel(span_y_list));
if numel(span_y_list) == 3
    rank_names = {'翼根側', '中央', '翼端側'};
    for r_k = 1:3
        pos_labels{y_ord(r_k)} = rank_names{r_k};
    end
else
    for r_k = 1:numel(span_y_list)
        if r_k == 1
            pos_labels{y_ord(r_k)} = '翼根側';
        elseif r_k == numel(span_y_list)
            pos_labels{y_ord(r_k)} = '翼端側';
        else
            pos_labels{y_ord(r_k)} = sprintf('中央%d', r_k - 1);
        end
    end
end

for i = 1:numel(span_y_list)
    y_pos = span_y_list(i);
    eta   = y_pos / span_length;

    % 線形補間でスパン位置 y_pos の翼断面を生成
    wing_sec = interpolate_wing_section(af_root, af_tip, chord_root, chord_tip, eta);

    cfg_pair = cell(1, numel(sides_to_generate));
    for s_idx = 1:numel(sides_to_generate)
        cfg_i = base_cfg;
        cfg_i.wing_sec     = wing_sec;
        cfg_i.tangent_side = lower(sides_to_generate{s_idx});
        cfg_pair{s_idx}    = cfg_i;
    end

    % 翼型飛び出しチェック＆非接触制約付き傾き自動調整
    [pair_at_y, chk_i] = check_and_adjust_saibashi(cfg_pair, chk_opts);
    preview_pairs{i} = pair_at_y;

    for s_idx = 1:numel(pair_at_y)
        res_i = pair_at_y{s_idx};
        lbl   = sprintf('%s_%s_%s', section_name, pos_labels{i}, upper(res_i.tangent_side));
        items{end+1} = struct('res', res_i, 'label', lbl, 'span_y', y_pos); %#ok<SAGROW>
        for w = 1:numel(res_i.warnings)
            fprintf('  [警告 %s] %s\n', lbl, res_i.warnings{w});
        end
    end
    for w = 1:numel(chk_i.warnings)
        fprintf('  [%s y=%.0f] %s\n', pos_labels{i}, y_pos, chk_i.warnings{w});
    end
end

%% ===== 4. 1:1 実寸PDFマスター＆2D DXF＆寸法一覧CSVの一括出力 =====
report = export_saibashi_pdf(items, output_dir, pdf_opts);
if pdf_opts.export_dxf
    dxf_report = export_saibashi_dxf(items, fullfile(output_dir, 'DXF'), ...
        struct('section_name', section_name, 'overlap_mm', pdf_opts.overlap_mm));
else
    dxf_report = [];
end

fprintf('\n=====================================================\n');
fprintf('  %s 菜箸切断マスター 一括生成結果 (%d 本)\n', section_name, numel(items));
fprintf('=====================================================\n');
disp(report.summary);

fprintf('出力PDF (%d ファイル):\n', numel(report.pdf_files));
for k = 1:numel(report.pdf_files)
    fprintf('  - %s\n', report.pdf_files{k});
end
if ~isempty(dxf_report)
    fprintf('出力2D DXF (%d ファイル・外形線のみ):\n', numel(dxf_report.dxf_files));
    for k = 1:numel(dxf_report.dxf_files)
        fprintf('  - %s\n', dxf_report.dxf_files{k});
    end
end
if ~isempty(report.csv_file)
    fprintf('寸法一覧CSV:\n  - %s\n', report.csv_file);
end

%% ===== 5. 翼型付き断面＆3Dプレビュー表示（指定した3か所すべて） =====
for i = 1:numel(preview_pairs)
    plot_saibashi_3d(preview_pairs{i}, true, ...
        sprintf('%s Pos %d (y=%.0f mm, c=%.1f mm)', ...
                section_name, i, span_y_list(i), preview_pairs{i}{1}.wing_sec.chord));
end
