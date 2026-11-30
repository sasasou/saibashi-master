function report = export_saibashi_pdf(items, output_dir, opts)
% EXPORT_SAIBASHI_PDF 菜箸切断用の1:1実寸展開型紙をPDFとして出力する（A4/A3二通り・自動最適配置）
%
%   report = export_saibashi_pdf(items, output_dir, opts)
%
% 特徴:
%   - 上下の枠・ヘッダー・フッターを省き、各マスターの内側隅に識別情報のみ記載
%   - 2D矩形パッキング（0°横置き・90°縦置き・混在配置を比較）により、用紙枚数が最小かつ
%     切り出しやすい配置・向きを自動選択
%   - paper_size = 'both'（既定）で A4版 と A3版 の二通りを同時出力（サブフォルダ A4/, A3/）
%   - 菜箸全長が用紙有効幅に収まらない場合、自動でつなぎ合わせ分割（Part 1/2, 2/2, ...）
%     を行い、位置合わせ線（青い線＋▲▼マーク）と継ぎのりしろ（既定 15 mm）を付与

    if nargin < 3 || isempty(opts)
        opts = struct();
    end

    section_name      = get_opt(opts, 'section_name',      'SECTION_1');
    paper_req         = upper(get_opt(opts, 'paper_size',  'BOTH'));
    layout_mode_raw   = lower(get_opt(opts, 'layout_mode', 'auto_tile'));
    pack_on_sheet     = get_opt(opts, 'pack_on_sheet',     true);
    overlap_mm        = get_opt(opts, 'overlap_mm',        10.0);
    splice_overlap_mm = get_opt(opts, 'splice_overlap_mm', 15.0);
    band_tail_mm      = get_opt(opts, 'band_tail_mm',      35.0);
    margin_mm         = get_opt(opts, 'margin_mm',         7.0);  % プリンタ最小余白に配慮した省余白
    slot_gap_mm       = get_opt(opts, 'slot_gap_mm',       4.5);  % 切り出しやすい最小間隔
    export_csv        = get_opt(opts, 'export_csv',        true);

    switch layout_mode_raw
        case {'auto', 'auto_tile', 'tile'}
            layout_mode = 'auto_tile';
        case {'ends_only', 'split'}
            layout_mode = 'ends_only';
        case 'combined'
            layout_mode = 'combined';
        otherwise
            error('export_saibashi_pdf:InvalidLayout', ...
                'layout_mode は ''auto_tile'', ''ends_only'', ''combined'' のいずれかを指定してください。');
    end

    switch paper_req
        case 'BOTH'
            paper_list = {'A4', 'A3'};
        case 'A4'
            paper_list = {'A4'};
        case 'A3'
            paper_list = {'A3'};
        otherwise
            error('export_saibashi_pdf:InvalidPaper', ...
                'paper_size は ''both'', ''A4'', ''A3'' のいずれかを指定してください。');
    end

    item_list = normalize_items(items, section_name);
    if ~exist(output_dir, 'dir')
        mkdir(output_dir);
    end

    pdf_files_all  = {};
    pdf_files_a4   = {};
    pdf_files_a3   = {};
    pack_strategy_a4 = '';
    pack_strategy_a3 = '';
    parts_a4       = nan(numel(item_list), 1);
    parts_a3       = nan(numel(item_list), 1);
    layout_desc    = cell(numel(item_list), 1);
    datum_gaps     = nan(numel(item_list), 1);

    for p_idx = 1:numel(paper_list)
        psize = paper_list{p_idx};
        if numel(paper_list) > 1
            sub_dir = fullfile(output_dir, psize);
        else
            sub_dir = output_dir;
        end
        if ~exist(sub_dir, 'dir')
            mkdir(sub_dir);
        end

        [files_p, meta_p] = export_for_single_paper( ...
            item_list, sub_dir, section_name, psize, layout_mode, ...
            pack_on_sheet, overlap_mm, splice_overlap_mm, band_tail_mm, ...
            margin_mm, slot_gap_mm);

        pdf_files_all = [pdf_files_all; files_p]; %#ok<AGROW>
        if strcmp(psize, 'A4')
            pdf_files_a4     = files_p;
            parts_a4         = meta_p.n_parts;
            pack_strategy_a4 = meta_p.pack_strategy;
        else
            pdf_files_a3     = files_p;
            parts_a3         = meta_p.n_parts;
            pack_strategy_a3 = meta_p.pack_strategy;
        end
        layout_desc = meta_p.layout_desc;
        datum_gaps  = meta_p.datum_gap;
    end

    summary_tbl = build_summary_table(item_list, parts_a4, parts_a3, layout_desc, datum_gaps);
    csv_file = '';
    if export_csv
        csv_file = fullfile(output_dir, sprintf('%s_cutting_list.csv', sanitize_filename(section_name)));
        writetable(summary_tbl, csv_file);
    end

    report = struct();
    report.pdf_files        = pdf_files_all;
    report.pdf_files_a4     = pdf_files_a4;
    report.pdf_files_a3     = pdf_files_a3;
    report.pack_strategy_a4 = pack_strategy_a4;
    report.pack_strategy_a3 = pack_strategy_a3;
    report.csv_file         = csv_file;
    report.summary          = summary_tbl;
end

%% ===== 1つの用紙サイズ (A4 または A3) に対する自動最適配置PDF生成 =====
function [pdf_files, meta] = export_for_single_paper( ...
        item_list, target_dir, section_name, paper_size, layout_mode, ...
        pack_on_sheet, overlap_mm, splice_overlap_mm, band_tail_mm, ...
        margin_mm, slot_gap_mm)

    % 用紙基本寸法（横向き基準: 長辺 W_mm × 短辺 H_mm） [mm]
    switch paper_size
        case 'A4'
            W_mm = 297.0;
            H_mm = 210.0;
        case 'A3'
            W_mm = 420.0;
            H_mm = 297.0;
    end

    W_area = W_mm - 2 * margin_mm;
    H_area = H_mm - 2 * margin_mm;

    n_items = numel(item_list);
    meta.n_parts       = ones(n_items, 1);
    meta.layout_desc   = cell(n_items, 1);
    meta.datum_gap     = nan(n_items, 1);
    meta.pack_strategy = 'single';

    slots = {};

    for i = 1:n_items
        it  = item_list{i};
        res = it.res;
        strip_h = res.circumference + overlap_mm;

        L_max       = res.L_total_max;
        fits_single = (L_max <= W_area - 1.0);

        if strcmp(layout_mode, 'combined') || (strcmp(layout_mode, 'auto_tile') && fits_single)
            s = struct();
            s.kind         = 'full';
            s.item_idx     = i;
            s.res          = res;
            s.label        = it.label;
            s.span_y       = it.span_y;
            s.part_idx     = 1;
            s.n_parts      = 1;
            s.x_seg_start  = 0;
            s.x_seg_end    = L_max;
            s.has_left_sp  = false;
            s.has_right_sp = false;
            s.splice_id_L  = 0;
            s.splice_id_R  = 0;
            s.slot_w       = L_max;
            s.slot_h       = strip_h;
            slots{end+1}   = s; %#ok<AGROW>

            meta.n_parts(i)     = 1;
            meta.layout_desc{i} = 'FULL (1/1)';

        elseif strcmp(layout_mode, 'auto_tile')
            W_seg_max = W_area - 1.0 - splice_overlap_mm;
            if W_seg_max < 40
                error('export_saibashi_pdf:PaperTooSmall', ...
                    '用紙幅が狭すぎて分割できません (W_seg_max=%.1f mm)。', W_seg_max);
            end
            n_parts = ceil(L_max / W_seg_max);

            cuts    = linspace(0, L_max, n_parts + 1);
            safe_lo = res.depth_main + 6.0;
            safe_hi = L_max - res.depth_rear - 6.0;
            if safe_hi > safe_lo
                for m = 2:n_parts
                    if cuts(m) < safe_lo && (L_max - safe_lo) <= (n_parts - m + 1) * W_seg_max
                        cuts(m) = safe_lo;
                    elseif cuts(m) > safe_hi && safe_hi <= (m - 1) * W_seg_max
                        cuts(m) = safe_hi;
                    end
                end
            end

            % 2分割時: 短辺(H_area)にも回転配置しやすい位置へ分割点を安全範囲内で微調整
            if n_parts == 2 && safe_hi > safe_lo
                short_lim = H_area - 0.5;
                % Case A: 両パーツとも短辺に収まるなら縦並び高密度配置を優先
                if (L_max + splice_overlap_mm <= 2 * short_lim)
                    cut_min = max(safe_lo, L_max - short_lim);
                    cut_max = min(safe_hi, short_lim - splice_overlap_mm);
                    if cut_min <= cut_max
                        cuts(2) = min(cut_max, max(cut_min, cuts(2)));
                    end
                else
                    % Case B: Part 2 だけ短辺に収め、Part 1 の右側空き領域に縦配置できるように調整
                    cut_opt = max(cuts(2), L_max - short_lim);
                    if (cut_opt >= safe_lo) && (cut_opt <= safe_hi) && ...
                       (cut_opt + splice_overlap_mm + slot_gap_mm + strip_h <= W_area) && ...
                       (L_max - cut_opt <= short_lim)
                        cuts(2) = cut_opt;
                    end
                end
            end

            for m = 1:n_parts
                has_r = (m < n_parts);
                tab_r = 0;
                if has_r, tab_r = splice_overlap_mm; end

                s = struct();
                s.kind         = 'tile';
                s.item_idx     = i;
                s.res          = res;
                s.label        = it.label;
                s.span_y       = it.span_y;
                s.part_idx     = m;
                s.n_parts      = n_parts;
                s.x_seg_start  = cuts(m);
                s.x_seg_end    = cuts(m + 1);
                s.has_left_sp  = (m > 1);
                s.has_right_sp = has_r;
                s.splice_id_L  = m - 1;
                s.splice_id_R  = m;
                s.slot_w       = (s.x_seg_end - s.x_seg_start) + tab_r;
                s.slot_h       = strip_h;
                slots{end+1}   = s; %#ok<AGROW>
            end

            meta.n_parts(i)     = n_parts;
            meta.layout_desc{i} = sprintf('SPLIT (%d parts)', n_parts);

        else
            tail_eff    = compute_effective_tail(res, band_tail_mm, W_area);
            datum_gap   = (res.w_rear_min - tail_eff) - (res.w_main_max + tail_eff);
            gap_draw    = 10.0;
            w_band_main = res.depth_main + tail_eff;
            w_band_rear = res.depth_rear + tail_eff;

            s = struct();
            s.kind      = 'ends_only';
            s.item_idx  = i;
            s.res       = res;
            s.label     = it.label;
            s.span_y    = it.span_y;
            s.part_idx  = 1;
            s.n_parts   = 1;
            s.tail_eff  = tail_eff;
            s.gap_draw  = gap_draw;
            s.datum_gap = datum_gap;
            s.slot_w    = w_band_main + gap_draw + w_band_rear;
            s.slot_h    = strip_h;
            slots{end+1} = s; %#ok<AGROW>

            meta.n_parts(i)     = 1;
            meta.layout_desc{i} = 'ENDS_ONLY';
            meta.datum_gap(i)   = datum_gap;
        end
    end

    % --- 2D自動最適配置（横統一 / 縦統一 / 縦横混在を比較し最小ページ数＆切りやすさを選択） ---
    n_slots = numel(slots);
    if pack_on_sheet
        [pages, strategy_name] = pack_slots_optimal_2d(slots, W_area, H_area, slot_gap_mm);
        meta.pack_strategy = strategy_name;
    else
        pages = cell(n_slots, 1);
        for s_i = 1:n_slots
            sl = slots{s_i};
            pl = struct('slot_idx', s_i, 'x', 0, 'y', 0, 'w', sl.slot_w, 'h', sl.slot_h, 'rotated', false);
            pages{s_i} = pl;
        end
        meta.pack_strategy = 'one_per_page';
    end

    n_pages   = numel(pages);
    pdf_files = cell(n_pages, 1);

    for p = 1:n_pages
        placements = pages{p};
        if pack_on_sheet && n_slots > 1
            fname = sprintf('%s_%s_sheet%02d.pdf', sanitize_filename(section_name), paper_size, p);
        else
            sl0 = slots{placements(1).slot_idx};
            if sl0.n_parts > 1
                fname = sprintf('%s_%s_part%dof%d.pdf', sanitize_filename(sl0.label), paper_size, sl0.part_idx, sl0.n_parts);
            else
                fname = sprintf('%s_%s.pdf', sanitize_filename(sl0.label), paper_size);
            end
        end
        pdf_path = fullfile(target_dir, fname);
        render_pdf_page_2d(slots, placements, pdf_path, W_mm, H_mm, ...
                           margin_mm, W_area, H_area, overlap_mm, splice_overlap_mm);
        pdf_files{p} = pdf_path;
    end
end

%% ===== 2D MaxRects 自動最適パッキング（横統一 / 縦統一 / 混在を自動比較） =====
function [best_pages, best_name] = pack_slots_optimal_2d(slots, W_area, H_area, gap)
    % 3つの候補戦略をすべて試し、以下の優先順位で最適案を採用:
    %   1) ページ数が最小
    %   2) 同ページ数なら「向き統一（横のみ or 縦のみ）」を「混在」より優先（ハサミで切りやすい）
    %   3) 同点なら余白バランス（最大充填時の余裕）が大きい案を採用
    cands = { ...
        struct('name', 'horizontal_2d', 'mode', 'horiz', 'mix_pen', 0), ...
        struct('name', 'vertical_2d',   'mode', 'vert',  'mix_pen', 0), ...
        struct('name', 'mixed_2d',      'mode', 'mixed', 'mix_pen', 1) ...
    };

    best_pages = {};
    best_name  = 'horizontal_2d';
    best_score = [inf, inf, inf];

    for c_i = 1:numel(cands)
        cand = cands{c_i};
        [ok, pages, n_rot_mixed] = run_maxrects_packing(slots, W_area, H_area, gap, cand.mode);
        if ~ok
            continue;
        end
        n_pg = numel(pages);
        % 実際に混在しているか（全部0°または全部90°ならペナルティ0）
        if n_rot_mixed == 0
            m_pen = 0;
        else
            m_pen = cand.mix_pen;
        end
        % 最終ページの占有高・幅がコンパクトな方を微優先
        last_cnt = numel(pages{end});
        sc = [n_pg, m_pen, -last_cnt];

        if is_score_better(sc, best_score)
            best_score = sc;
            best_pages = pages;
            best_name  = cand.name;
        end
    end

    % 万が一どの戦略でも収まらない特大パーツがある場合（combined強制モード等）は安全フォールバック
    if isempty(best_pages)
        n_slots = numel(slots);
        best_pages = cell(n_slots, 1);
        for s_i = 1:n_slots
            sl = slots{s_i};
            best_pages{s_i} = struct('slot_idx', s_i, 'x', 0, 'y', 0, ...
                                     'w', sl.slot_w, 'h', sl.slot_h, 'rotated', false);
        end
        best_name = 'fallback_single';
    end
end

function tf = is_score_better(a, b)
    tf = false;
    for k = 1:numel(a)
        if a(k) < b(k)
            tf = true;
            return;
        elseif a(k) > b(k)
            return;
        end
    end
end

function [ok, pages, n_rot_mixed] = run_maxrects_packing(slots, W_area, H_area, gap, mode)
    ok          = true;
    pages       = {};
    n_rot_mixed = 0;

    n_slots = numel(slots);
    if n_slots == 0
        return;
    end

    % 長辺降順（同長なら面積降順）でソートして詰め込み効率を最大化
    key_long = zeros(n_slots, 1);
    key_area = zeros(n_slots, 1);
    for i = 1:n_slots
        key_long(i) = max(slots{i}.slot_w, slots{i}.slot_h);
        key_area(i) = slots{i}.slot_w * slots{i}.slot_h;
    end
    [~, order] = sortrows([-key_long, -key_area, (1:n_slots).']);

    % 仮想ビン寸法に +gap を足すことで、パーツ間ギャップ >= gap かつ外周無駄ゼロを両立
    W_bin = W_area + gap;
    H_bin = H_area + gap;

    bins = {}; % 各ビン: struct('free', [x y w h; ...], 'placements', struct array)

    for idx_k = 1:n_slots
        s_i = order(idx_k);
        sl  = slots{s_i};
        w0  = sl.slot_w;
        h0  = sl.slot_h;

        % 許可する向きを列挙: [pw_actual, ph_actual, is_rot]
        orient_list = {};
        if strcmp(mode, 'horiz')
            if (w0 <= W_area + 1e-6) && (h0 <= H_area + 1e-6)
                orient_list{end+1} = [w0, h0, 0]; %#ok<AGROW>
            end
        elseif strcmp(mode, 'vert')
            if (h0 <= W_area + 1e-6) && (w0 <= H_area + 1e-6)
                orient_list{end+1} = [h0, w0, 1]; %#ok<AGROW>
            end
        else % 'mixed'
            if (w0 <= W_area + 1e-6) && (h0 <= H_area + 1e-6)
                orient_list{end+1} = [w0, h0, 0]; %#ok<AGROW>
            end
            if (h0 <= W_area + 1e-6) && (w0 <= H_area + 1e-6)
                orient_list{end+1} = [h0, w0, 1]; %#ok<AGROW>
            end
        end

        if isempty(orient_list)
            ok = false;
            return;
        end

        % 既存ビン全体から Best-Short-Side-Fit で最適配置を探索
        best_bin_idx = 0;
        best_rect    = [];
        best_rot     = false;
        best_w       = 0;
        best_h       = 0;
        best_fit     = [inf, inf, inf];

        for b_i = 1:numel(bins)
            free_r = bins{b_i}.free;
            for f_i = 1:size(free_r, 1)
                fx = free_r(f_i, 1); fy = free_r(f_i, 2);
                fw = free_r(f_i, 3); fh = free_r(f_i, 4);

                for o_i = 1:numel(orient_list)
                    pw  = orient_list{o_i}(1);
                    ph  = orient_list{o_i}(2);
                    rot = logical(orient_list{o_i}(3));
                    pw_g = pw + gap;
                    ph_g = ph + gap;

                    if (pw_g <= fw + 1e-6) && (ph_g <= fh + 1e-6)
                        rem_x   = fw - pw_g;
                        rem_y   = fh - ph_g;
                        short_s = min(rem_x, rem_y);
                        long_s  = max(rem_x, rem_y);
                        % 既存ビン優先、短辺余り最小、左・上（または下）寄せ
                        fit_sc  = [short_s, long_s, fy * 0.001 + fx * 0.0001];
                        if is_score_better(fit_sc, best_fit)
                            best_fit     = fit_sc;
                            best_bin_idx = b_i;
                            best_rect    = [fx, fy, pw_g, ph_g];
                            best_rot     = rot;
                            best_w       = pw;
                            best_h       = ph;
                        end
                    end
                end
            end
        end

        % どの既存ビンにも入らない場合は新しいページを作成
        if best_bin_idx == 0
            new_bin = struct();
            new_bin.free       = [0, 0, W_bin, H_bin];
            new_bin.placements = struct('slot_idx', {}, 'x', {}, 'y', {}, 'w', {}, 'h', {}, 'rotated', {});
            bins{end+1}        = new_bin; %#ok<AGROW>
            best_bin_idx       = numel(bins);

            % 最初の向きを選択（mixed 時は横置き優先）
            pw  = orient_list{1}(1);
            ph  = orient_list{1}(2);
            best_rot  = logical(orient_list{1}(3));
            best_w    = pw;
            best_h    = ph;
            best_rect = [0, 0, pw + gap, ph + gap];
        end

        % 配置確定＆空き矩形リストの分割・剪定
        pl = struct('slot_idx', s_i, 'x', best_rect(1), 'y', best_rect(2), ...
                    'w', best_w, 'h', best_h, 'rotated', best_rot);
        bin_cur = bins{best_bin_idx};
        bin_cur.placements(end+1) = pl;
        bin_cur.free = split_and_prune_free_rects(bin_cur.free, best_rect);
        bins{best_bin_idx} = bin_cur; %#ok<AGROW>
    end

    % 結果をページ配列へ変換し、回転混在数をカウント
    n_bins = numel(bins);
    pages  = cell(n_bins, 1);
    for b_i = 1:n_bins
        pls = bins{b_i}.placements;
        pages{b_i} = pls;
        rots = [pls.rotated];
        if any(rots) && ~all(rots)
            n_rot_mixed = n_rot_mixed + 1;
        end
    end
end

function free_out = split_and_prune_free_rects(free_in, used)
    ux = used(1); uy = used(2); uw = used(3); uh = used(4);
    ux2 = ux + uw; uy2 = uy + uh;
    eps_v = 1e-6;

    free_new = zeros(0, 4);
    for i = 1:size(free_in, 1)
        fx = free_in(i, 1); fy = free_in(i, 2);
        fw = free_in(i, 3); fh = free_in(i, 4);
        fx2 = fx + fw; fy2 = fy + fh;

        % 重なりがなければそのまま保持
        if (ux >= fx2 - eps_v) || (ux2 <= fx + eps_v) || ...
           (uy >= fy2 - eps_v) || (uy2 <= fy + eps_v)
            free_new(end+1, :) = [fx, fy, fw, fh]; %#ok<AGROW>
            continue;
        end

        % 左側余白
        if ux > fx + eps_v
            free_new(end+1, :) = [fx, fy, ux - fx, fh]; %#ok<AGROW>
        end
        % 右側余白
        if ux2 < fx2 - eps_v
            free_new(end+1, :) = [ux2, fy, fx2 - ux2, fh]; %#ok<AGROW>
        end
        % 下側余白
        if uy > fy + eps_v
            free_new(end+1, :) = [fx, fy, fw, uy - fy]; %#ok<AGROW>
        end
        % 上側余白
        if uy2 < fy2 - eps_v
            free_new(end+1, :) = [fx, uy2, fw, fy2 - uy2]; %#ok<AGROW>
        end
    end

    % 他の空き矩形に完全に包含される冗長矩形を除去
    n = size(free_new, 1);
    keep = true(n, 1);
    for i = 1:n
        if ~keep(i), continue; end
        ax1 = free_new(i, 1); ay1 = free_new(i, 2);
        ax2 = ax1 + free_new(i, 3); ay2 = ay1 + free_new(i, 4);
        if free_new(i, 3) < 1.0 || free_new(i, 4) < 1.0
            keep(i) = false;
            continue;
        end
        for j = 1:n
            if i == j || ~keep(j), continue; end
            bx1 = free_new(j, 1); by1 = free_new(j, 2);
            bx2 = bx1 + free_new(j, 3); by2 = by1 + free_new(j, 4);
            if (ax1 >= bx1 - eps_v) && (ay1 >= by1 - eps_v) && ...
               (ax2 <= bx2 + eps_v) && (ay2 <= by2 + eps_v)
                keep(i) = false;
                break;
            end
        end
    end
    free_out = free_new(keep, :);
end

%% ===== 1ページ分の1:1実寸PDF描画（2D配置・中央バランス寄せ） =====
function render_pdf_page_2d(slots, placements, pdf_path, W_mm, H_mm, ...
                            margin_mm, W_area, H_area, overlap_mm, splice_overlap_mm)

    W_cm = W_mm / 10.0;
    H_cm = H_mm / 10.0;
    fig = figure('Visible', 'off', ...
                 'Color', 'w', ...
                 'Units', 'centimeters', ...
                 'Position', [0, 0, W_cm, H_cm], ...
                 'PaperUnits', 'centimeters', ...
                 'PaperSize', [W_cm, H_cm], ...
                 'PaperPositionMode', 'manual', ...
                 'PaperPosition', [0, 0, W_cm, H_cm], ...
                 'InvertHardcopy', 'off');
    cleanupObj = onCleanup(@() close_if_valid(fig));

    ax = axes('Parent', fig, ...
              'Units', 'normalized', ...
              'Position', [0, 0, 1, 1], ...
              'PositionConstraint', 'innerposition', ...
              'XLim', [0, W_mm], ...
              'YLim', [0, H_mm], ...
              'Visible', 'off');
    hold(ax, 'on');

    % 配置グループ全体を用紙の有効エリア内で均等中央寄せ（4辺のプリンタ余白を最大化）
    max_x = max(arrayfun(@(pl) pl.x + pl.w, placements));
    max_y = max(arrayfun(@(pl) pl.y + pl.h, placements));
    x_shift = margin_mm + max(0, (W_area - max_x) / 2);
    y_shift = margin_mm + max(0, (H_area - max_y) / 2);

    for k = 1:numel(placements)
        pl = placements(k);
        sl = slots{pl.slot_idx};
        draw_slot_2d(ax, sl, x_shift + pl.x, y_shift + pl.y, pl.rotated, ...
                     overlap_mm, splice_overlap_mm);
    end

    print(fig, pdf_path, '-dpdf', '-vector');
end

%% ===== 1スロット分のコンパクト描画（0° / 90°反時計回り厳密1:1剛体変換対応） =====
function draw_slot_2d(ax, sl, box_x0, box_y0, rotated, overlap_mm, splice_overlap_mm)
    res     = sl.res;
    circ    = res.circumference;
    total_h = circ + overlap_mm;

    % 剛体座標変換: ローカル (u: 軸方向 0..slot_w, v: 円周方向 0..total_h) -> 用紙 (X, Y)
    %   rotated = false: X = box_x0 + u,             Y = box_y0 + v  (det = +1)
    %   rotated = true : X = box_x0 + (total_h - v), Y = box_y0 + u  (det = +1, 鏡映なし)
    if rotated
        tx = @(u, v) box_x0 + (total_h - v);
        ty = @(u, v) box_y0 + u;
        t_rot = 90;
    else
        tx = @(u, v) box_x0 + u;
        ty = @(u, v) box_y0 + v;
        t_rot = 0;
    end

    % のりしろ延長込みの展開データ生成
    n_ov   = max(20, round(overlap_mm / max(circ, 1e-6) * numel(res.phi)));
    v_base = res.y_circ + circ / 2;
    if overlap_mm > 0
        v_ov        = linspace(circ, circ + overlap_mm, n_ov + 1);
        v_ov        = v_ov(2:end);
        v_ext       = [v_base, v_ov];
        phi_ov      = (v_ov - circ / 2) / res.r_out;
        phi_wrapped = mod(phi_ov + pi, 2*pi) - pi;
        w_main_ext  = [res.w_main, interp1(res.phi, res.w_main, phi_wrapped, 'linear')];
        w_rear_ext  = [res.w_rear, interp1(res.phi, res.w_rear, phi_wrapped, 'linear')];
    else
        v_ext      = v_base;
        w_main_ext = res.w_main;
        w_rear_ext = res.w_rear;
    end

    u_main_rel = w_main_ext - res.w_main_min;
    u_rear_rel = w_rear_ext - res.w_main_min;

    % 隅っこ用の簡潔な識別テキスト
    adj_tag = '';
    if isfield(res, 'tilt_adjust') && res.tilt_adjust.was_adjusted
        adj_tag = sprintf(' (%+.2fdeg)', res.tilt_adjust.delta_angle_deg);
    end
    miter_tag = '';
    if isfield(res, 'miter_cut') && res.miter_cut.applied
        miter_tag = ' MITER';
    end
    if strcmp(sl.kind, 'full')
        corner_tag = sprintf('%s%s [L=%.1f%s]', sl.label, adj_tag, res.L_total_max, miter_tag);
    elseif strcmp(sl.kind, 'tile')
        corner_tag = sprintf('%s%s [%d/%d L=%.1f%s]', sl.label, adj_tag, sl.part_idx, sl.n_parts, res.L_total_max, miter_tag);
    else
        corner_tag = sprintf('%s%s [L=%.1f G=%.1f%s]', sl.label, adj_tag, res.L_total_max, sl.datum_gap, miter_tag);
    end

    if strcmp(sl.kind, 'full') || strcmp(sl.kind, 'tile')
        x0    = sl.x_seg_start;
        x1    = sl.x_seg_end;
        tab_r = 0;
        if sl.has_right_sp, tab_r = splice_overlap_mm; end

        if sl.has_left_sp
            uL_curve = zeros(size(v_ext));
        else
            uL_curve = u_main_rel - x0;
        end

        if sl.has_right_sp
            uR_body  = repmat(x1 - x0, size(v_ext));
            uR_curve = repmat((x1 - x0) + tab_r, size(v_ext));
        else
            uR_body  = u_rear_rel - x0;
            uR_curve = uR_body;
        end

        % 本体領域と継ぎ代の薄塗り
        pu_b = [uL_curve, fliplr(uR_body)];
        pv_b = [v_ext,    fliplr(v_ext)];
        patch(ax, tx(pu_b, pv_b), ty(pu_b, pv_b), [0.96, 0.98, 1.00], 'EdgeColor', 'none');
        if sl.has_right_sp
            pu_t = [uR_body, fliplr(uR_curve)];
            pv_t = [v_ext,   fliplr(v_ext)];
            patch(ax, tx(pu_t, pv_t), ty(pu_t, pv_t), [0.95, 0.99, 0.93], 'EdgeColor', 'none');
        end

        % 上下の直線エッジ（型紙切り抜き境界）
        plot(ax, tx([uL_curve(1), uR_curve(1)], [0, 0]), ...
                 ty([uL_curve(1), uR_curve(1)], [0, 0]), 'k-', 'LineWidth', 0.8);
        plot(ax, tx([uL_curve(end), uR_curve(end)], [total_h, total_h]), ...
                 ty([uL_curve(end), uR_curve(end)], [total_h, total_h]), 'k-', 'LineWidth', 0.8);

        % 0 deg 基準線（赤一点鎖線）とのりしろ境界（青破線）
        v_0 = circ / 2;
        uL0 = interp1(v_ext, uL_curve, v_0, 'linear');
        uR0 = interp1(v_ext, uR_curve, v_0, 'linear');
        plot(ax, tx([uL0, uR0], [v_0, v_0]), ty([uL0, uR0], [v_0, v_0]), ...
             '-.', 'Color', [0.85, 0.1, 0.1], 'LineWidth', 0.85);

        if overlap_mm > 0
            v_s = circ;
            uLs = interp1(v_ext, uL_curve, v_s, 'linear');
            uRs = interp1(v_ext, uR_body,  v_s, 'linear');
            plot(ax, tx([uLs, uRs], [v_s, v_s]), ty([uLs, uRs], [v_s, v_s]), ...
                 '--', 'Color', [0.15, 0.40, 0.80], 'LineWidth', 0.75);
        end

        % 左端（カット曲線 or SPLICE合わせ実線）
        if sl.has_left_sp
            plot(ax, tx([0, 0], [0, total_h]), ty([0, 0], [0, total_h]), ...
                 '-', 'Color', [0.05, 0.30, 0.80], 'LineWidth', 1.1);
            draw_compact_splice_mark_2d(ax, tx, ty, t_rot, 0, circ, total_h, sl.splice_id_L, 'left');
            u_label_pos = 3.0;
        else
            plot(ax, tx(uL_curve, v_ext), ty(uL_curve, v_ext), 'k-', 'LineWidth', 1.4);
            u_label_pos = (res.depth_main - x0) + 3.0;
            text(ax, tx(u_label_pos, 1.4), ty(u_label_pos, 1.4), 'M', ...
                 'FontSize', 5.8, 'FontWeight', 'bold', 'Color', [0.25, 0.25, 0.25], ...
                 'HorizontalAlignment', 'left', 'VerticalAlignment', 'bottom', 'Rotation', t_rot);
        end

        % 右端（カット曲線 or SPLICE合わせ破線＋継ぎ代枠）
        if sl.has_right_sp
            u_spR  = x1 - x0;
            u_tabR = u_spR + tab_r;
            plot(ax, tx([u_spR, u_spR], [0, total_h]), ty([u_spR, u_spR], [0, total_h]), ...
                 '--', 'Color', [0.05, 0.30, 0.80], 'LineWidth', 1.0);
            plot(ax, tx([u_tabR, u_tabR], [0, total_h]), ty([u_tabR, u_tabR], [0, total_h]), ...
                 'k-', 'LineWidth', 0.7);
            draw_compact_splice_mark_2d(ax, tx, ty, t_rot, u_spR, circ, total_h, sl.splice_id_R, 'right');
            u_mid_tab = 0.5 * (u_spR + u_tabR);
            text(ax, tx(u_mid_tab, 1.5), ty(u_mid_tab, 1.5), sprintf('S%d', sl.splice_id_R), ...
                 'FontSize', 5.8, 'Color', [0.15, 0.45, 0.20], 'FontWeight', 'bold', ...
                 'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', 'Rotation', t_rot);
        else
            plot(ax, tx(uR_curve, v_ext), ty(uR_curve, v_ext), 'k-', 'LineWidth', 1.4);
            u_rear_lbl = (res.L_total_max - res.depth_rear - x0) - 3.0;
            text(ax, tx(u_rear_lbl, 1.4), ty(u_rear_lbl, 1.4), 'R', ...
                 'FontSize', 5.8, 'FontWeight', 'bold', 'Color', [0.25, 0.25, 0.25], ...
                 'HorizontalAlignment', 'right', 'VerticalAlignment', 'bottom', 'Rotation', t_rot);
        end

        % マスター内側隅っこに識別名を小さく記載
        if overlap_mm >= 5
            v_tag = circ + overlap_mm / 2;
            va    = 'middle';
        else
            v_tag = total_h - 1.2;
            va    = 'top';
        end
        lbl_font = get_pdf_label_font();
        text(ax, tx(u_label_pos, v_tag), ty(u_label_pos, v_tag), corner_tag, ...
             'FontName', lbl_font, 'FontSize', 6.4, 'FontWeight', 'bold', 'Color', [0.12, 0.12, 0.12], ...
             'Interpreter', 'none', 'HorizontalAlignment', 'left', 'VerticalAlignment', va, ...
             'Rotation', t_rot);

    else
        % --- 両端帯のみ（ends_only） ---
        tail_eff    = sl.tail_eff;
        w_band_main = res.depth_main + tail_eff;
        w_band_rear = res.depth_rear + tail_eff;
        gap_draw    = sl.gap_draw;

        u_left_1  = 0;
        u_right_1 = w_band_main;
        u_left_2  = u_right_1 + gap_draw;
        u_right_2 = u_left_2 + w_band_rear;
        v_0       = circ / 2;

        % 主桁側帯
        u_mc = u_left_1 + u_main_rel;
        pu1  = [u_mc, u_right_1, u_right_1];
        pv1  = [v_ext, v_ext(end), v_ext(1)];
        patch(ax, tx(pu1, pv1), ty(pu1, pv1), [0.96, 0.98, 1.00], 'EdgeColor', 'none');
        plot(ax, tx([u_mc(1), u_right_1], [0, 0]), ty([u_mc(1), u_right_1], [0, 0]), 'k-', 'LineWidth', 0.8);
        plot(ax, tx([u_mc(end), u_right_1], [total_h, total_h]), ty([u_mc(end), u_right_1], [total_h, total_h]), 'k-', 'LineWidth', 0.8);
        plot(ax, tx([u_right_1, u_right_1], [0, total_h]), ty([u_right_1, u_right_1], [0, total_h]), 'b-', 'LineWidth', 0.9);
        u_mc0 = interp1(v_ext, u_mc, v_0, 'linear');
        plot(ax, tx([u_mc0, u_right_1], [v_0, v_0]), ty([u_mc0, u_right_1], [v_0, v_0]), '-.', 'Color', [0.85, 0.1, 0.1], 'LineWidth', 0.85);
        if overlap_mm > 0
            u_mcs = interp1(v_ext, u_mc, circ, 'linear');
            plot(ax, tx([u_mcs, u_right_1], [circ, circ]), ty([u_mcs, u_right_1], [circ, circ]), '--', 'Color', [0.15, 0.40, 0.80], 'LineWidth', 0.75);
        end
        plot(ax, tx(u_mc, v_ext), ty(u_mc, v_ext), 'k-', 'LineWidth', 1.4);

        % リアスパー側帯
        u_rc = u_right_2 - (res.w_rear_max - w_rear_ext);
        pu2  = [u_left_2, u_rc, u_left_2];
        pv2  = [v_ext(1), v_ext, v_ext(end)];
        patch(ax, tx(pu2, pv2), ty(pu2, pv2), [0.96, 0.98, 1.00], 'EdgeColor', 'none');
        plot(ax, tx([u_left_2, u_rc(1)], [0, 0]), ty([u_left_2, u_rc(1)], [0, 0]), 'k-', 'LineWidth', 0.8);
        plot(ax, tx([u_left_2, u_rc(end)], [total_h, total_h]), ty([u_left_2, u_rc(end)], [total_h, total_h]), 'k-', 'LineWidth', 0.8);
        plot(ax, tx([u_left_2, u_left_2], [0, total_h]), ty([u_left_2, u_left_2], [0, total_h]), 'b-', 'LineWidth', 0.9);
        u_rc0 = interp1(v_ext, u_rc, v_0, 'linear');
        plot(ax, tx([u_left_2, u_rc0], [v_0, v_0]), ty([u_left_2, u_rc0], [v_0, v_0]), '-.', 'Color', [0.85, 0.1, 0.1], 'LineWidth', 0.85);
        if overlap_mm > 0
            u_rcs = interp1(v_ext, u_rc, circ, 'linear');
            plot(ax, tx([u_left_2, u_rcs], [circ, circ]), ty([u_left_2, u_rcs], [circ, circ]), '--', 'Color', [0.15, 0.40, 0.80], 'LineWidth', 0.75);
        end
        plot(ax, tx(u_rc, v_ext), ty(u_rc, v_ext), 'k-', 'LineWidth', 1.4);

        % 両帯の内側隅に識別ラベル
        v_tag    = circ + overlap_mm / 2;
        lbl_font = get_pdf_label_font();
        text(ax, tx(u_right_1 - 1.5, v_tag), ty(u_right_1 - 1.5, v_tag), ['M: ', corner_tag], ...
             'FontName', lbl_font, 'FontSize', 5.8, 'FontWeight', 'bold', 'Interpreter', 'none', ...
             'HorizontalAlignment', 'right', 'VerticalAlignment', 'middle', 'Rotation', t_rot);
        text(ax, tx(u_left_2 + 1.5, v_tag), ty(u_left_2 + 1.5, v_tag), ['R: ', sl.label], ...
             'FontName', lbl_font, 'FontSize', 5.8, 'FontWeight', 'bold', 'Interpreter', 'none', ...
             'HorizontalAlignment', 'left', 'VerticalAlignment', 'middle', 'Rotation', t_rot);
    end
end

%% ===== コンパクトなつなぎ合わせマーク（内側のみ・回転対応） =====
function draw_compact_splice_mark_2d(ax, tx, ty, t_rot, u_sp, circ, total_h, sp_id, side_str)
    col   = [0.05, 0.30, 0.80];
    tri_w = 1.4; tri_h = 1.6;
    pu1 = [u_sp - tri_w, u_sp + tri_w, u_sp];
    pv1 = [0, 0, tri_h];
    pu2 = [u_sp - tri_w, u_sp + tri_w, u_sp];
    pv2 = [total_h, total_h, total_h - tri_h];
    patch(ax, tx(pu1, pv1), ty(pu1, pv1), col, 'EdgeColor', 'none');
    patch(ax, tx(pu2, pv2), ty(pu2, pv2), col, 'EdgeColor', 'none');
    plot(ax, tx(u_sp, circ/2), ty(u_sp, circ/2), '+', 'Color', col, 'MarkerSize', 5.5, 'LineWidth', 1.0);

    if strcmp(side_str, 'left')
        text(ax, tx(u_sp + 1.8, 1.5), ty(u_sp + 1.8, 1.5), sprintf('S%d', sp_id), ...
             'FontSize', 5.8, 'Color', col, 'FontWeight', 'bold', ...
             'HorizontalAlignment', 'left', 'VerticalAlignment', 'bottom', 'Rotation', t_rot);
    end
end

%% ===== 補助関数群 =====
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
        error('export_saibashi_pdf:InvalidInput', 'items の形式が不正です。');
    end

    for i = 1:numel(item_list)
        if ~isfield(item_list{i}, 'label') || isempty(item_list{i}.label)
            item_list{i}.label = sprintf('%s_%02d', default_label, i);
        end
        if ~isfield(item_list{i}, 'span_y') || isempty(item_list{i}.span_y)
            item_list{i}.span_y = NaN;
        end
    end
end

function tail_eff = compute_effective_tail(res, band_tail_mm, W_area)
    gap_draw = 10.0;
    total_w_req = res.depth_main + res.depth_rear + 2*band_tail_mm + gap_draw;
    if total_w_req > W_area - 6
        tail_eff = max(10.0, (W_area - 10 - gap_draw - res.depth_main - res.depth_rear) / 2);
    else
        tail_eff = band_tail_mm;
    end
end

function tbl = build_summary_table(item_list, parts_a4, parts_a3, layout_desc, datum_gaps)
    n = numel(item_list);
    Label          = cell(n, 1);
    Side           = cell(n, 1);
    Span_y_mm      = nan(n, 1);
    Chord_mm       = nan(n, 1);
    Parts_A4       = parts_a4;
    Parts_A3       = parts_a3;
    Layout         = layout_desc;
    L_max_mm       = zeros(n, 1);
    L_ref_mm       = zeros(n, 1);
    L_min_mm       = zeros(n, 1);
    Depth_Main     = zeros(n, 1);
    Depth_Rear     = zeros(n, 1);
    Datum_Gap_mm   = round(datum_gaps, 2);
    Slope_deg      = zeros(n, 1);
    TiltAdj_deg    = zeros(n, 1);
    Miter_Trim_mm  = zeros(n, 1);
    Skin_Clear_mm  = nan(n, 1);
    Strut_Gap_mm   = nan(n, 1);
    Airfoil_Status = cell(n, 1);

    for i = 1:n
        it  = item_list{i};
        res = it.res;
        Label{i}        = it.label;
        Side{i}         = upper(res.tangent_side);
        Span_y_mm(i)    = it.span_y;
        if ~isempty(res.wing_sec)
            Chord_mm(i) = res.wing_sec.chord;
        end
        L_max_mm(i)     = round(res.L_total_max, 2);
        L_ref_mm(i)     = round(res.L_ref, 2);
        L_min_mm(i)     = round(res.L_total_min, 2);
        Depth_Main(i)   = round(res.depth_main, 2);
        Depth_Rear(i)   = round(res.depth_rear, 2);
        Slope_deg(i)    = round(res.tangent.slope_deg, 2);
        if isfield(res, 'tilt_adjust')
            TiltAdj_deg(i) = round(res.tilt_adjust.delta_angle_deg, 3);
        end
        if isfield(res, 'miter_cut') && res.miter_cut.applied
            if isfield(res.miter_cut, 'trim_mm')
                Miter_Trim_mm(i) = round(res.miter_cut.trim_mm, 2);
            elseif isfield(res.miter_cut, 'max_trim_mm')
                Miter_Trim_mm(i) = round(res.miter_cut.max_trim_mm, 2);
            end
        end
        if isfield(res, 'airfoil_check')
            Skin_Clear_mm(i)  = round(res.airfoil_check.min_clearance, 2);
            Airfoil_Status{i} = res.airfoil_check.status_text;
        else
            Airfoil_Status{i} = 'N/A';
        end
        if isfield(res, 'strut_gap_mm')
            Strut_Gap_mm(i) = round(res.strut_gap_mm, 2);
        end
    end

    tbl = table(Label, Side, Span_y_mm, Chord_mm, Parts_A4, Parts_A3, Layout, ...
                L_max_mm, L_ref_mm, L_min_mm, Depth_Main, Depth_Rear, Datum_Gap_mm, ...
                Slope_deg, TiltAdj_deg, Miter_Trim_mm, Skin_Clear_mm, Strut_Gap_mm, Airfoil_Status);
end

function fname = get_pdf_label_font()
    if ispc
        fname = 'Yu Gothic UI';
    else
        fname = get(0, 'DefaultTextFontName');
    end
end

function s = sanitize_filename(str)
    s = char(str);
    s = strrep(s, '翼根側', 'ROOT');
    s = strrep(s, '中央',   'MID');
    s = strrep(s, '翼端側', 'TIP');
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

function close_if_valid(h)
    if ~isempty(h) && isvalid(h)
        close(h);
    end
end
