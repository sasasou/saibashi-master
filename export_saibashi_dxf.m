function report = export_saibashi_dxf(items, output_dir, opts)
% EXPORT_SAIBASHI_DXF 菜箸切断用マスターの1:1実寸2D DXFデータを出力する（Trotec Ruby対応）
%
%   report = export_saibashi_dxf(items, output_dir, opts)
%
% Trotec Ruby 向け仕様:
%   - AutoCAD R12 (AC1009) 互換 DXF（単位: mm、1:1実寸、点線・破線一切なし）
%   - レイヤーはすべて同一（単一レイヤー '0'）
%   - 色分け（ACIカラー）:
%       ・切断線（マスター外周の閉じたPOLYLINE） : 赤   (ACI 1 / RGB 255,0,0)
%       ・印刷用紙の輪郭（矩形POLYLINE）           : 黄色 (ACI 2 / RGB 255,255,0)
%       ・それ以外の実線や文字（識別名・M/R等）    : デフォルト (ByLayer / ACI 7)
%   - レーザーカッター切断範囲限界（横 1245 mm × 縦 710 mm）の自動超過判定:
%       ・用紙サイズが横 1245 mm または縦 710 mm のどちらか一方でも超える場合、
%         report.exceeds_laser_limit = true として詳細を返し、通常実行時は警告を発行します。
%       ・opts.dry_run = true を指定すると、ファイル書き出しを行わずに用紙サイズと
%         超過判定結果のみを返します（GUI での確認ダイアログ表示用）。
%
% 入力:
%   items      : export_saibashi_pdf と同じ items セル配列または単体 res 構造体
%   output_dir : 出力フォルダ（例: output/S5/DXF）
%   opts       : オプション構造体
%     .section_name      : 区間名（既定 'SECTION_1'）
%     .overlap_mm        : 円周方向のりしろ幅 [mm]（既定 10.0）
%     .sheet_mode        : 用紙サイズ指定
%                            'auto'       : 全本を収める最小用紙枠を自動算出（既定）
%                            'trotec_max' : 1245 × 710 mm
%                            'A3'         : 420 × 297 mm
%                            'A4'         : 297 × 210 mm
%                            'custom'     : sheet_w_mm × sheet_h_mm を使用
%     .sheet_w_mm        : カスタム用紙の横幅 [mm]（既定 1245.0）
%     .sheet_h_mm        : カスタム用紙の縦幅 [mm]（既定 710.0）
%     .margin_mm         : 用紙周囲余白 [mm]（既定 10.0）
%     .gap_mm            : パーツ間余白 [mm]（既定 8.0）
%     .laser_max_w_mm    : レーザー切断限界 横 [mm]（既定 1245.0）
%     .laser_max_h_mm    : レーザー切断限界 縦 [mm]（既定 710.0）
%     .export_combined   : 一括シートDXFを出力するか（既定 true）
%     .export_individual : 個別DXFを出力するか（既定 true）
%     .dry_run           : true のとき書き出さず判定結果のみ返す（既定 false）

    if nargin < 3 || isempty(opts)
        opts = struct();
    end

    section_name      = get_opt(opts, 'section_name',      'SECTION_1');
    overlap_mm        = get_opt(opts, 'overlap_mm',        10.0);
    sheet_mode        = lower(get_opt(opts, 'sheet_mode',  'auto'));
    sheet_w_in        = get_opt(opts, 'sheet_w_mm',        1245.0);
    sheet_h_in        = get_opt(opts, 'sheet_h_mm',        710.0);
    margin_mm         = get_opt(opts, 'margin_mm',         10.0);
    gap_mm            = get_opt(opts, 'gap_mm',            8.0);
    laser_max_w       = get_opt(opts, 'laser_max_w_mm',    1245.0);
    laser_max_h       = get_opt(opts, 'laser_max_h_mm',    710.0);
    export_combined   = get_opt(opts, 'export_combined',   true);
    export_individual = get_opt(opts, 'export_individual', true);
    dry_run           = get_opt(opts, 'dry_run',           false);

    item_list = normalize_items(items, section_name);
    n = numel(item_list);
    contours = cell(n, 1);
    for i = 1:n
        contours{i} = build_master_outer_contour(item_list{i}.res, overlap_mm);
    end

    % --- 用紙レイアウト計画（一括シート & 個別シート） ---
    [sheets, max_sheet_w, max_sheet_h] = plan_dxf_sheets( ...
        contours, sheet_mode, sheet_w_in, sheet_h_in, margin_mm, gap_mm, laser_max_w, laser_max_h);

    % 個別シートの最大サイズも念のためチェック対象に含める
    ind_margin = 5.0;
    ind_sizes  = zeros(n, 2);
    for i = 1:n
        ind_sizes(i, 1) = contours{i}.width  + 2 * ind_margin;
        ind_sizes(i, 2) = contours{i}.height + 2 * ind_margin;
    end
    overall_max_w = max_sheet_w;
    overall_max_h = max_sheet_h;
    if export_individual && ~export_combined && n >= 1
        overall_max_w = max(ind_sizes(:, 1));
        overall_max_h = max(ind_sizes(:, 2));
    elseif export_individual && n >= 1
        overall_max_w = max(overall_max_w, max(ind_sizes(:, 1)));
        overall_max_h = max(overall_max_h, max(ind_sizes(:, 2)));
    end

    % --- レーザーカッター切断範囲限界（横 1245 mm × 縦 710 mm）判定 ---
    over_w = (overall_max_w > laser_max_w + 1e-6);
    over_h = (overall_max_h > laser_max_h + 1e-6);
    exceeds_limit = over_w || over_h;

    if over_w && over_h
        over_reason = sprintf('横 (%.1f > %.0f mm) および 縦 (%.1f > %.0f mm) の両方が超過', ...
                              overall_max_w, laser_max_w, overall_max_h, laser_max_h);
    elseif over_w
        over_reason = sprintf('横幅が超過 (%.1f mm > 上限 %.0f mm)', overall_max_w, laser_max_w);
    elseif over_h
        over_reason = sprintf('縦幅が超過 (%.1f mm > 上限 %.0f mm)', overall_max_h, laser_max_h);
    else
        over_reason = '';
    end

    report = struct();
    report.dxf_files           = {};
    report.combined_files      = {};
    report.combined_file       = '';
    report.individual_files    = {};
    report.output_dir          = output_dir;
    report.sheet_size_mm       = [max_sheet_w, max_sheet_h];
    report.overall_max_size_mm = [overall_max_w, overall_max_h];
    report.laser_limit_mm      = [laser_max_w, laser_max_h];
    report.exceeds_laser_limit = exceeds_limit;
    report.over_w              = over_w;
    report.over_h              = over_h;
    report.laser_limit_msg     = over_reason;

    if dry_run
        return;
    end

    if exceeds_limit
        warning('export_saibashi_dxf:ExceedsLaserLimit', ...
            'DXFの印刷用紙サイズ (横 %.1f mm × 縦 %.1f mm) がレーザーカッター切断範囲限界 (%.0f × %.0f mm) を超えています: %s', ...
            overall_max_w, overall_max_h, laser_max_w, laser_max_h, over_reason);
    end

    if ~exist(output_dir, 'dir')
        mkdir(output_dir);
    end

    combined_files   = {};
    individual_files = {};

    % --- 1. 一括シートDXF出力（黄色=用紙輪郭、赤=切断線、デフォルト=文字、すべてレイヤー0） ---
    if export_combined && ~isempty(sheets)
        n_sh = numel(sheets);
        combined_files = cell(n_sh, 1);
        for s_i = 1:n_sh
            sh = sheets{s_i};
            if n_sh == 1
                fname = [sanitize_filename(section_name), '_all.dxf'];
            else
                fname = sprintf('%s_sheet%02d.dxf', sanitize_filename(section_name), s_i);
            end
            dxf_path = fullfile(output_dir, fname);
            write_sheet_dxf(dxf_path, sh, contours, item_list);
            combined_files{s_i} = dxf_path;
        end
    end

    % --- 2. 個別DXF出力（1本1ファイル：黄色=用紙輪郭、赤=切断線、デフォルト=文字、すべてレイヤー0） ---
    if export_individual && n >= 1
        individual_files = cell(n, 1);
        for i = 1:n
            sh_ind = struct();
            sh_ind.W = ind_sizes(i, 1);
            sh_ind.H = ind_sizes(i, 2);
            sh_ind.placements = struct('idx', i, 'x', ind_margin, 'y', ind_margin, 'rotated', false);

            base_fn  = sanitize_filename(item_list{i}.label);
            dxf_path = fullfile(output_dir, [base_fn, '.dxf']);
            write_sheet_dxf(dxf_path, sh_ind, contours, item_list);
            individual_files{i} = dxf_path;
        end
    end

    dxf_files_all = [combined_files; individual_files];
    report.dxf_files        = dxf_files_all;
    report.combined_files   = combined_files;
    if ~isempty(combined_files)
        report.combined_file = combined_files{1};
    end
    report.individual_files = individual_files;
end

%% ===== DXFシート配置計画（auto / 固定サイズ・カスタムサイズ） =====
function [sheets, max_W, max_H] = plan_dxf_sheets( ...
        contours, sheet_mode, sheet_w_in, sheet_h_in, margin_mm, gap_mm, laser_max_w, laser_max_h)

    n = numel(contours);
    sheets = {};
    max_W  = 0;
    max_H  = 0;
    if n == 0
        return;
    end

    switch sheet_mode
        case 'trotec_max'
            fixed_W = laser_max_w;
            fixed_H = laser_max_h;
            is_auto = false;
        case 'a3'
            fixed_W = 420.0;
            fixed_H = 297.0;
            is_auto = false;
        case 'a4'
            fixed_W = 297.0;
            fixed_H = 210.0;
            is_auto = false;
        case 'custom'
            fixed_W = max(10.0, sheet_w_in);
            fixed_H = max(10.0, sheet_h_in);
            is_auto = false;
        otherwise % 'auto'
            fixed_W = 0;
            fixed_H = 0;
            is_auto = true;
    end

    if is_auto
        % 自動フィット: まず縦1列で並べてみて、縦がレーザー上限(710 mm)を超えるなら多列配置で収める
        max_cw = max(cellfun(@(c) c.width, contours));
        sum_ch = sum(cellfun(@(c) c.height, contours)) + gap_mm * max(0, n - 1);

        if sum_ch + 2 * margin_mm <= laser_max_h
            % 1列にスッキリ整列
            pls = repmat(struct('idx', 1, 'x', 0, 'y', 0, 'rotated', false), n, 1);
            yc = margin_mm;
            for i = 1:n
                pls(i) = struct('idx', i, 'x', margin_mm, 'y', yc, 'rotated', false);
                yc = yc + contours{i}.height + gap_mm;
            end
            sh = struct('W', max_cw + 2 * margin_mm, 'H', sum_ch + 2 * margin_mm, 'placements', pls);
            sheets = {sh};
            max_W  = sh.W;
            max_H  = sh.H;
        else
            % 縦上限(laser_max_h)内に収まるよう複数列（左→右）へ折り返し配置
            col_h_lim = laser_max_h - 2 * margin_mm;
            pls = repmat(struct('idx', 1, 'x', 0, 'y', 0, 'rotated', false), n, 1);
            xc = margin_mm;
            yc = margin_mm;
            col_max_w = 0;
            used_w = 0;
            used_h = 0;
            for i = 1:n
                cw = contours{i}.width;
                ch = contours{i}.height;
                if (yc > margin_mm + 1e-6) && (yc - margin_mm + ch > col_h_lim)
                    xc = xc + col_max_w + gap_mm;
                    yc = margin_mm;
                    col_max_w = 0;
                end
                pls(i) = struct('idx', i, 'x', xc, 'y', yc, 'rotated', false);
                col_max_w = max(col_max_w, cw);
                used_w    = max(used_w, xc + cw);
                used_h    = max(used_h, yc + ch);
                yc = yc + ch + gap_mm;
            end
            sh = struct('W', used_w + margin_mm, 'H', used_h + margin_mm, 'placements', pls);
            sheets = {sh};
            max_W  = sh.W;
            max_H  = sh.H;
        end
    else
        % 固定 / カスタム用紙サイズにシェルフ詰め込み（収まらなければ複数シートへ分割）
        W_avail = fixed_W - 2 * margin_mm;
        H_avail = fixed_H - 2 * margin_mm;

        sheets = {};
        cur_pls = struct('idx', {}, 'x', {}, 'y', {}, 'rotated', {});
        xc = margin_mm;
        yc = margin_mm;
        row_h = 0;

        for i = 1:n
            cw = contours{i}.width;
            ch = contours{i}.height;

            % 横置き・90°回転のどちらが収まるか判定（基本は横置き優先）
            rot = false;
            pw = cw; ph = ch;
            fits_h = (cw <= W_avail + 1e-6) && (ch <= H_avail + 1e-6);
            fits_v = (ch <= W_avail + 1e-6) && (cw <= H_avail + 1e-6);
            if ~fits_h && fits_v
                rot = true;
                pw = ch; ph = cw;
            end

            % 現在行の右に置けるか確認
            if ~isempty(cur_pls) && (xc + pw > fixed_W - margin_mm + 1e-6)
                xc = margin_mm;
                yc = yc + row_h + gap_mm;
                row_h = 0;
            end

            % 現在シートの縦に収まらなければ新シートへ
            if ~isempty(cur_pls) && (yc + ph > fixed_H - margin_mm + 1e-6)
                sheets{end+1} = struct('W', fixed_W, 'H', fixed_H, 'placements', cur_pls); %#ok<AGROW>
                cur_pls = struct('idx', {}, 'x', {}, 'y', {}, 'rotated', {});
                xc = margin_mm;
                yc = margin_mm;
                row_h = 0;
            end

            cur_pls(end+1) = struct('idx', i, 'x', xc, 'y', yc, 'rotated', rot); %#ok<AGROW>
            xc    = xc + pw + gap_mm;
            row_h = max(row_h, ph);
        end

        if ~isempty(cur_pls)
            sheets{end+1} = struct('W', fixed_W, 'H', fixed_H, 'placements', cur_pls);
        end

        max_W = fixed_W;
        max_H = fixed_H;
    end
end

%% ===== 1シート分の Trotec Ruby 互換 DXF 書き出し =====
function write_sheet_dxf(dxf_path, sh, contours, item_list)
    % 色仕様（すべて同一レイヤー '0'）:
    %   color = 2 (黄色)     : 印刷用紙の輪郭矩形
    %   color = 1 (赤)       : 切断線（マスター外周）
    %   color = 0 (デフォルト): 文字やその他の実線（ByLayer = ACI 7）

    n_pl  = numel(sh.placements);
    polys = cell(1 + n_pl, 1);

    % 1. 印刷用紙の輪郭（黄色: ACI 2）
    polys{1} = struct( ...
        'x', [0.0; sh.W; sh.W; 0.0], ...
        'y', [0.0; 0.0;  sh.H; sh.H], ...
        'color', 2);

    % 2. 各マスターの切断線（赤: ACI 1）と識別文字（デフォルト: ByLayer）
    texts = {};
    for k = 1:n_pl
        pl  = sh.placements(k);
        c   = contours{pl.idx};
        it  = item_list{pl.idx};
        res = it.res;

        if pl.rotated
            % 90°反時計回り剛体変換（鏡映なし）
            tx = @(u, v) pl.x + (c.height - v);
            ty = @(u, v) pl.y + u;
            t_rot = 90.0;
        else
            tx = @(u, v) pl.x + u;
            ty = @(u, v) pl.y + v;
            t_rot = 0.0;
        end

        % 切断線（赤: ACI 1）
        polys{1 + k} = struct( ...
            'x', tx(c.x, c.y), ...
            'y', ty(c.x, c.y), ...
            'color', 1);

        % 識別ラベル＆M/R文字（デフォルト色: color = 0 -> ByLayer）
        ascii_lbl = to_ascii_label(it.label);
        miter_s   = '';
        if isfield(res, 'miter_cut') && res.miter_cut.applied
            miter_s = ' MITER';
        end
        lbl_str = sprintf('%s [L=%.1f%s]', ascii_lbl, res.L_total_max, miter_s);

        u_lbl = res.depth_main + 4.0;
        v_lbl = max(2.0, c.height - 6.0);
        texts{end+1} = struct('x', tx(u_lbl, v_lbl), 'y', ty(u_lbl, v_lbl), ...
                              'height', 3.5, 'rot', t_rot, 'text', lbl_str, 'color', 0); %#ok<AGROW>
        texts{end+1} = struct('x', tx(u_lbl, 2.0), 'y', ty(u_lbl, 2.0), ...
                              'height', 3.0, 'rot', t_rot, 'text', 'M', 'color', 0); %#ok<AGROW>
        u_r = max(u_lbl + 12.0, res.L_total_max - res.depth_rear - 7.0);
        texts{end+1} = struct('x', tx(u_r, 2.0), 'y', ty(u_r, 2.0), ...
                              'height', 3.0, 'rot', t_rot, 'text', 'R', 'color', 0); %#ok<AGROW>
    end

    write_dxf_r12_single_layer(dxf_path, polys, texts);
end

%% ===== マスター1本分の閉じた外周輪郭ポリライン生成（1:1 mm） =====
function c = build_master_outer_contour(res, overlap_mm)
    circ    = res.circumference;
    total_h = circ + overlap_mm;

    y_base = res.y_circ + circ / 2;
    if overlap_mm > 0
        n_ov        = max(20, round(overlap_mm / max(circ, 1e-6) * numel(res.phi)));
        y_ov        = linspace(circ, circ + overlap_mm, n_ov + 1);
        y_ov        = y_ov(2:end);
        y_ext       = [y_base, y_ov];
        phi_ov      = (y_ov - circ / 2) / res.r_out;
        phi_wrapped = mod(phi_ov + pi, 2*pi) - pi;
        w_main_ext  = [res.w_main, interp1(res.phi, res.w_main, phi_wrapped, 'linear')];
        w_rear_ext  = [res.w_rear, interp1(res.phi, res.w_rear, phi_wrapped, 'linear')];
    else
        y_ext      = y_base;
        w_main_ext = res.w_main;
        w_rear_ext = res.w_rear;
    end

    x_main = w_main_ext - res.w_main_min;
    x_rear = w_rear_ext - res.w_main_min;

    px_raw = [x_rear(:); flipud(x_main(:))];
    py_raw = [y_ext(:);  flipud(y_ext(:))];

    n_raw = numel(px_raw);
    keep  = true(n_raw, 1);
    for k = 2:n_raw
        if hypot(px_raw(k) - px_raw(k-1), py_raw(k) - py_raw(k-1)) < 1e-6
            keep(k) = false;
        end
    end
    px = px_raw(keep);
    py = py_raw(keep);
    if numel(px) >= 2 && hypot(px(end) - px(1), py(end) - py(1)) < 1e-6
        px = px(1:end-1);
        py = py(1:end-1);
    end

    c = struct();
    c.x      = px;
    c.y      = py;
    c.width  = max(px) - min(px);
    c.height = total_h;
end

%% ===== AutoCAD R12 (AC1009) 単一レイヤー DXF 書き出し =====
function write_dxf_r12_single_layer(filepath, polys, texts)
    xmin = inf; xmax = -inf;
    ymin = inf; ymax = -inf;
    for i = 1:numel(polys)
        xmin = min(xmin, min(polys{i}.x));
        xmax = max(xmax, max(polys{i}.x));
        ymin = min(ymin, min(polys{i}.y));
        ymax = max(ymax, max(polys{i}.y));
    end
    if ~isfinite(xmin)
        xmin = 0; xmax = 100; ymin = 0; ymax = 100;
    end

    fid = fopen(filepath, 'wb');
    if fid < 0
        error('export_saibashi_dxf:FileOpenFailed', 'DXFファイルを作成できません: %s', filepath);
    end
    c_close = onCleanup(@() fclose(fid));

    % --- HEADER SECTION ---
    w(fid, 0, 'SECTION');
    w(fid, 2, 'HEADER');
    w(fid, 9, '$ACADVER');
    w(fid, 1, 'AC1009');
    w(fid, 9, '$MEASUREMENT');
    w(fid, 70, 1);
    w(fid, 9, '$INSUNITS');
    w(fid, 70, 4);
    w(fid, 9, '$EXTMIN');
    w_pt(fid, xmin, ymin, 0.0);
    w(fid, 9, '$EXTMAX');
    w_pt(fid, xmax, ymax, 0.0);
    w(fid, 0, 'ENDSEC');

    % --- TABLES SECTION（線種 CONTINUOUS のみ、レイヤーは '0' のみ） ---
    w(fid, 0, 'SECTION');
    w(fid, 2, 'TABLES');

    w(fid, 0, 'TABLE');
    w(fid, 2, 'LTYPE');
    w(fid, 70, 1);
    w(fid, 0, 'LTYPE');
    w(fid, 2, 'CONTINUOUS');
    w(fid, 70, 0);
    w(fid, 3, 'Solid line');
    w(fid, 72, 65);
    w(fid, 73, 0);
    w(fid, 40, 0.0);
    w(fid, 0, 'ENDTAB');

    w(fid, 0, 'TABLE');
    w(fid, 2, 'LAYER');
    w(fid, 70, 1);
    w(fid, 0, 'LAYER');
    w(fid, 2, '0');
    w(fid, 70, 0);
    w(fid, 62, 7);
    w(fid, 6, 'CONTINUOUS');
    w(fid, 0, 'ENDTAB');

    w(fid, 0, 'ENDSEC');

    % --- ENTITIES SECTION（すべて同一レイヤー '0'） ---
    w(fid, 0, 'SECTION');
    w(fid, 2, 'ENTITIES');

    for i = 1:numel(polys)
        p = polys{i};
        w(fid, 0, 'POLYLINE');
        w(fid, 8, '0');
        w(fid, 6, 'CONTINUOUS');
        if p.color > 0
            w(fid, 62, p.color);
        end
        w(fid, 66, 1);
        w(fid, 70, 1); % Closed polyline
        w_pt(fid, 0.0, 0.0, 0.0);

        nx = numel(p.x);
        for k = 1:nx
            w(fid, 0, 'VERTEX');
            w(fid, 8, '0');
            if p.color > 0
                w(fid, 62, p.color);
            end
            w_pt(fid, p.x(k), p.y(k), 0.0);
        end
        w(fid, 0, 'SEQEND');
        w(fid, 8, '0');
    end

    for i = 1:numel(texts)
        t = texts{i};
        w(fid, 0, 'TEXT');
        w(fid, 8, '0');
        if t.color > 0
            w(fid, 62, t.color);
        end
        w_pt(fid, t.x, t.y, 0.0);
        w(fid, 40, t.height);
        if abs(t.rot) > 1e-6
            w(fid, 50, t.rot);
        end
        w(fid, 1, t.text);
    end

    w(fid, 0, 'ENDSEC');
    w(fid, 0, 'EOF');
end

function w(fid, code, val)
    if ischar(val) || isstring(val)
        fprintf(fid, '%d\r\n%s\r\n', code, char(val));
    elseif isinteger(val) || (isnumeric(val) && code >= 60 && code <= 79)
        fprintf(fid, '%d\r\n%d\r\n', code, round(val));
    else
        fprintf(fid, '%d\r\n%.6f\r\n', code, val);
    end
end

function w_pt(fid, x, y, z)
    fprintf(fid, '10\r\n%.6f\r\n20\r\n%.6f\r\n30\r\n%.6f\r\n', x, y, z);
end

%% ===== 補助関数 =====
function item_list = normalize_items(items, default_label)
    if isstruct(items) && isscalar(items) && isfield(items, 'w_main')
        item_list = {struct('res', items, 'label', default_label, 'span_y', NaN)};
    elseif iscell(items)
        item_list = items(:);
    elseif isstruct(items)
        item_list = cell(numel(items), 1);
        for i = 1:numel(items)
            item_list{i} = items(i);
        end
    else
        error('export_saibashi_dxf:InvalidInput', 'items の形式が不正です。');
    end

    for i = 1:numel(item_list)
        if ~isfield(item_list{i}, 'label') || isempty(item_list{i}.label)
            item_list{i}.label = sprintf('%s_%02d', default_label, i);
        end
    end
end

function s = to_ascii_label(str)
    s = char(str);
    s = strrep(s, '翼根側', 'ROOT');
    s = strrep(s, '中央',   'MID');
    s = strrep(s, '翼端側', 'TIP');
    s = regexprep(s, '[^\x20-\x7E]', '_');
end

function s = sanitize_filename(str)
    s = to_ascii_label(str);
    s = regexprep(s, '[^a-zA-Z0-9_\-]', '_');
    if isempty(s), s = 'saibashi'; end
end

function val = get_opt(s, name, default_val)
    if isfield(s, name) && ~isempty(s.(name))
        val = s.(name);
    else
        val = default_val;
    end
end
