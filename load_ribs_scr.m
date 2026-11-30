function scr = load_ribs_scr(path_in)
% LOAD_RIBS_SCR AutoCADリブ図面スクリプト(.scr)から全リブ情報を抽出する（単一ファイル／フォルダ両対応）
%
%   scr = load_ribs_scr(path_in)
%
% 対応入力:
%   1. 1区間の全リブがまとまった単一 .scr ファイル（例: combined.scr）
%   2. 区間内のリブが1枚ずつの .scr ファイルに分かれて入ったフォルダ
%      （各ファイルに `_UCS _O 0,0,<z>` がある形式、無い2D形式の両方に対応）
%
% 座標基準の正規化:
%   - 読み込んだ全リブの最小スパン位置（区間翼根端）を常に 0.0 mm として正規化します。
%   - 元の `_UCS _O` の絶対 z 座標は `rib.span_y_abs`、`scr.span_abs_min / max` に保持します。
%
% 出力構造体 scr:
%   scr.filepath       : 読み込みファイルまたはフォルダパス
%   scr.is_folder      : フォルダ読み込みか否か
%   scr.n_files        : 読み込んだ .scr ファイル数
%   scr.n_ribs         : リブ枚数
%   scr.span_min       : 正規化後の最小スパン位置 [mm]（常に 0.0）
%   scr.span_max       : 正規化後の最大スパン位置 [mm]（＝区間長）
%   scr.span_abs_min   : 元の _UCS _O 最小 z 座標 [mm]
%   scr.span_abs_max   : 元の _UCS _O 最大 z 座標 [mm]
%   scr.has_ucs_z      : _UCS _O からスパン位置を取得できたか
%   scr.ribs           : スパン昇順ソート済みの構造体配列 (1 x n_ribs)
%     .name            : リブ名（例 'I0-Spacer', 'I1', ...）
%     .span_y          : 区間翼根端を 0 mm としたスパン位置 [mm]
%     .span_y_abs      : 元の _UCS _O 絶対 z 座標 [mm]
%     .chord           : コード長 [mm]
%     .outline_X       : リブ外形ポリライン X 座標 [mm]
%     .outline_Z       : リブ外形ポリライン Z 座標 [mm]
%     .main            : 主桁楕円情報 struct('C', [X;Z], 'Dx_hole', ..., 'Dz_hole', ..., 'tilt_deg', ..., 'poly', ...)
%     .rear            : リアスパー円情報 struct('C', [X;Z], 'D_hole', ..., 'poly', ...)

    is_dir = isfolder(path_in);
    if is_dir
        d_list = dir(fullfile(path_in, '*.scr'));
        % サブディレクトリ・ドット始まりの隠しファイルを除外
        keep = ~[d_list.isdir] & ~startsWith({d_list.name}, '.');
        d_list = d_list(keep);
        % 直下に .scr が無く scr_3D サブフォルダがあれば自動でそこを参照（Pleiades_SCR.3 構成対応）
        if isempty(d_list) && isfolder(fullfile(path_in, 'scr_3D'))
            path_in = fullfile(path_in, 'scr_3D');
            d_list  = dir(fullfile(path_in, '*.scr'));
            keep    = ~[d_list.isdir] & ~startsWith({d_list.name}, '.');
            d_list  = d_list(keep);
        end
        if isempty(d_list)
            error('load_ribs_scr:NoScrInFolder', ...
                '指定フォルダ内に .scr ファイルが見つかりません: %s', path_in);
        end
        % 自然順ソート（例: I1.scr, I2.scr, ..., I10.scr）
        d_list = sort_dir_natural(d_list);
        file_list = arrayfun(@(f) fullfile(f.folder, f.name), d_list, 'UniformOutput', false);
    elseif exist(path_in, 'file')
        file_list = {path_in};
    else
        error('load_ribs_scr:NotFound', '指定された .scr ファイルまたはフォルダが見つかりません: %s', path_in);
    end

    % --- 全ファイルをパースしてリブを集約 ---
    all_ribs     = {};
    any_ucs_z    = false;
    all_have_ucs = true;

    for f_idx = 1:numel(file_list)
        [file_ribs, has_ucs] = parse_single_scr_file(file_list{f_idx});
        if ~isempty(file_ribs)
            if has_ucs
                any_ucs_z = true;
            else
                all_have_ucs = false;
            end
            for r_i = 1:numel(file_ribs)
                all_ribs{end+1} = file_ribs(r_i); %#ok<AGROW>
            end
        end
    end

    if isempty(all_ribs)
        error('load_ribs_scr:NoValidRibs', ...
            '有効なリブ形状（外形・主桁穴・リアスパー穴）を抽出できませんでした: %s', path_in);
    end

    ribs = [all_ribs{:}];

    % _UCS _O が一切含まれていない 2D 単体ファイル群の場合のフォールバック位置割り当て
    if ~any_ucs_z
        for k = 1:numel(ribs)
            if isnan(ribs(k).span_y_abs)
                ribs(k).span_y_abs = (k - 1) * 100.0; % 仮インデックス間隔
            end
        end
    elseif ~all_have_ucs
        % 一部のみ _UCS _O が無い場合は警告して 0 扱い
        for k = 1:numel(ribs)
            if isnan(ribs(k).span_y_abs)
                ribs(k).span_y_abs = 0.0;
            end
        end
    end

    % --- スパン昇順ソート＆重複排除（フォルダ内に個別ファイルと結合ファイルが混在した場合の対策） ---
    [~, ord] = sort([ribs.span_y_abs], 'ascend');
    ribs = ribs(ord);

    dedup_keep = true(1, numel(ribs));
    for k = 2:numel(ribs)
        same_z    = abs(ribs(k).span_y_abs - ribs(k-1).span_y_abs) < 1e-4;
        same_name = strcmpi(ribs(k).name, ribs(k-1).name);
        if same_z && same_name
            dedup_keep(k) = false;
        end
    end
    ribs = ribs(dedup_keep);

    % --- 区間翼根端（先頭リブ）を常に 0.0 mm へ正規化 ---
    span_abs_min = ribs(1).span_y_abs;
    span_abs_max = ribs(end).span_y_abs;
    for k = 1:numel(ribs)
        ribs(k).span_y = ribs(k).span_y_abs - span_abs_min;
    end

    scr = struct();
    scr.filepath     = path_in;
    scr.is_folder    = is_dir;
    scr.n_files      = numel(file_list);
    scr.n_ribs       = numel(ribs);
    scr.span_min     = 0.0;
    scr.span_max     = span_abs_max - span_abs_min;
    scr.span_abs_min = span_abs_min;
    scr.span_abs_max = span_abs_max;
    scr.has_ucs_z    = any_ucs_z;
    scr.ribs         = ribs;
end

%% ===== 1つの .scr ファイルをパース（複数ブロック結合版・1枚単体版の両対応） =====
function [ribs_out, has_ucs_z] = parse_single_scr_file(filepath)
    raw = fileread(filepath);
    [~, file_base] = fileparts(filepath);

    blocks = regexp(raw, '_UCS\s+_O\s+', 'split');
    if numel(blocks) >= 2
        blocks    = blocks(2:end);
        has_ucs_z = true;
    else
        % _UCS _O が含まれない単体リブ .scr の場合はファイル全体を1ブロックとして処理
        blocks    = {raw};
        has_ucs_z = false;
    end

    n_blocks  = numel(blocks);
    ribs_cell = cell(1, n_blocks);
    valid_cnt = 0;

    for b_idx = 1:n_blocks
        blk   = blocks{b_idx};
        lines = regexp(blk, '\r\n|\n|\r', 'split');
        if isempty(lines)
            continue;
        end

        % 1. スパン位置（_UCS _O 0,0,z の z 値）
        if has_ucs_z
            ucs_nums = sscanf(strrep(lines{1}, ',', ' '), '%f');
            if numel(ucs_nums) < 3
                continue;
            end
            span_y_abs = ucs_nums(3);
        else
            % _UCS _O が無い場合はファイル名から mm 数値（例: y0492, 492mm）を探し、無ければ NaN
            span_y_abs = parse_span_from_filename(file_base);
        end

        % 2. リブ名 (RIB_TEXT があれば優先、無ければファイル名)
        if n_blocks == 1
            rib_name = file_base;
        else
            rib_name = sprintf('%s_%02d', file_base, b_idx);
        end
        tok_name = regexp(blk, 'RIB_TEXT[^\n\r]*[\r\n]+TEXT\s+\S+\s+\S+\s+\S+\s+\S+\s+\S+\s+([^\r\n]+)', ...
                          'tokens', 'once');
        if ~isempty(tok_name)
            rib_name = strtrim(tok_name{1});
        end

        % 3. コード長 (CHORD)
        chord_len = NaN;
        tok_ch = regexp(blk, '-LAYER\s+M\s+CHORD[^\n\r]*[\r\n]+_LINE\s+([-\d\.]+),([-\d\.]+)\s+([-\d\.]+),([-\d\.]+)', ...
                        'tokens', 'once');
        if ~isempty(tok_ch)
            x1 = str2double(tok_ch{1}); z1 = str2double(tok_ch{2});
            x2 = str2double(tok_ch{3}); z2 = str2double(tok_ch{4});
            chord_len = hypot(x2 - x1, z2 - z1);
        end

        % 4. 主桁軸傾き (SPAR_AXIS)
        has_spar_axis = false;
        tilt_deg      = 0.0;
        tok_ax = regexp(blk, '-LAYER\s+M\s+SPAR_AXIS[^\n\r]*[\r\n]+_LINE\s+([-\d\.]+),([-\d\.]+)\s+([-\d\.]+),([-\d\.]+)', ...
                        'tokens', 'once');
        if ~isempty(tok_ax)
            ax_x1 = str2double(tok_ax{1}); ax_z1 = str2double(tok_ax{2});
            ax_x2 = str2double(tok_ax{3}); ax_z2 = str2double(tok_ax{4});
            ux = ax_x2 - ax_x1;
            uz = ax_z2 - ax_z1;
            if uz < 0
                ux = -ux; uz = -uz;
            end
            tilt_deg      = atan2d(-ux, uz);
            has_spar_axis = true;
        end

        % 5. リブ外形 (RIB_OUTLINE) および 桁穴 (SPAR_HOLE 優先、無ければ RIB_OUTLINE 内) を抽出
        rib_polys  = extract_layer_polylines(lines, 'RIB_OUTLINE');
        spar_polys = extract_layer_polylines(lines, 'SPAR_HOLE');
        if isempty(rib_polys)
            continue;
        end

        % リブ外形: RIB_OUTLINE の中で X 幅が最大のポリライン
        x_spans = cellfun(@(p) max(p(:,1)) - min(p(:,1)), rib_polys);
        [~, idx_out] = max(x_spans);
        outline_poly = rib_polys{idx_out};
        if isnan(chord_len)
            chord_len = max(outline_poly(:,1)) - min(outline_poly(:,1));
        end

        % 主桁穴・リアスパー穴の特定
        if numel(spar_polys) >= 2
            % SPAR_HOLE レイヤーが存在する場合（Pleiades_SCR.3 等）
            [main_poly, rear_poly] = pick_main_and_rear_polys(spar_polys);
        elseif numel(rib_polys) >= 3
            % SPAR_HOLE レイヤーが無い場合（combined.scr 等: RIB_OUTLINE の残りから特定）
            rem_polys = rib_polys;
            rem_polys(idx_out) = [];
            [main_poly, rear_poly] = pick_main_and_rear_polys(rem_polys);
        else
            continue;
        end

        main_info = fit_main_ellipse(main_poly, has_spar_axis, tilt_deg);
        rear_info = fit_rear_circle_robust(rear_poly);

        valid_cnt = valid_cnt + 1;
        r = struct();
        r.name       = rib_name;
        r.span_y     = span_y_abs; % 後段で span_abs_min を引いて 0 始まりに正規化
        r.span_y_abs = span_y_abs;
        r.chord      = chord_len;
        r.outline_X  = outline_poly(:, 1).';
        r.outline_Z  = outline_poly(:, 2).';
        r.main       = main_info;
        r.rear       = rear_info;
        ribs_cell{valid_cnt} = r;
    end

    if valid_cnt == 0
        ribs_out = struct([]);
    else
        ribs_out = [ribs_cell{1:valid_cnt}];
    end
end

%% ===== 候補ポリライン群から主桁穴（原点最寄り）とリアスパー穴（最後縁側の円形穴）を特定 =====
function [main_poly, rear_poly] = pick_main_and_rear_polys(polys)
    n = numel(polys);
    if n == 2
        % 2個のみ（SPAR_HOLE レイヤー標準）: X中心が小さい方を主桁、大きい方をリアスパー
        cx1 = mean(polys{1}(:,1));
        cx2 = mean(polys{2}(:,1));
        if cx1 <= cx2
            main_poly = polys{1};
            rear_poly = polys{2};
        else
            main_poly = polys{2};
            rear_poly = polys{1};
        end
        return;
    end

    % 3個以上（RIB_OUTLINE に肉抜き穴も混在する場合）:
    % 主桁穴 = 中心が原点 (0,0) に最も近いポリライン
    c_dist = zeros(1, n);
    cx_all = zeros(1, n);
    aspect = zeros(1, n);
    for i = 1:n
        p = polys{i};
        cx = 0.5 * (min(p(:,1)) + max(p(:,1)));
        cz = 0.5 * (min(p(:,2)) + max(p(:,2)));
        w  = max(p(:,1)) - min(p(:,1));
        h  = max(p(:,2)) - min(p(:,2));
        c_dist(i) = hypot(cx, cz);
        cx_all(i) = cx;
        aspect(i) = w / max(h, 1e-6);
    end
    [~, idx_main] = min(c_dist);
    main_poly = polys{idx_main};

    % リアスパー穴 = 主桁より後方かつ円形（0.75 <= W/H <= 1.35）の中で最も後縁側（最大 cx）
    cand_rear = find((1:n ~= idx_main) & (cx_all > cx_all(idx_main) + 50) & ...
                     (aspect >= 0.75) & (aspect <= 1.35));
    if ~isempty(cand_rear)
        [~, rel_i] = max(cx_all(cand_rear));
        idx_rear   = cand_rear(rel_i);
    else
        % フォールバック: 主桁以外で最大 cx
        others = find(1:n ~= idx_main);
        [~, rel_i] = max(cx_all(others));
        idx_rear   = others(rel_i);
    end
    rear_poly = polys{idx_rear};
end

%% ===== ファイル名からのスパン位置推測（_UCS _O が無い単体ファイル用フォールバック） =====
function val = parse_span_from_filename(file_base)
    val = NaN;
    tok = regexp(file_base, '(?:[yYzZ]|_)(\d+(?:\.\d+)?)(?:mm)?$', 'tokens', 'once');
    if ~isempty(tok)
        val = str2double(tok{1});
    end
end

%% ===== 自然順ソート（例: I1.scr < I2.scr < I10.scr） =====
function d_sorted = sort_dir_natural(d_list)
    n = numel(d_list);
    keys = cell(n, 1);
    for i = 1:n
        % 数字部分をゼロ埋めして辞書順＝自然順になるキーを作る
        keys{i} = regexprep(lower(d_list(i).name), '(\d+)', '${sprintf(''%08d'', str2double($1))}');
    end
    [~, ord] = sort(keys);
    d_sorted = d_list(ord);
end

%% ===== 指定レイヤー配下の _PLINE 座標群をすべて抽出 =====
function polys = extract_layer_polylines(lines, target_layer)
    polys      = {};
    curr_layer = '';
    in_pline   = false;
    pts        = [];

    for i = 1:numel(lines)
        ln = strtrim(lines{i});
        if isempty(ln)
            if in_pline && ~isempty(pts)
                polys{end+1} = pts; %#ok<AGROW>
                pts = [];
            end
            in_pline = false;
            continue;
        end

        if startsWith(ln, '-LAYER')
            if in_pline && ~isempty(pts)
                polys{end+1} = pts; %#ok<AGROW>
                pts = [];
            end
            in_pline = false;
            tok = regexp(ln, '-LAYER\s+[MS]\s+(\S+)', 'tokens', 'once');
            if ~isempty(tok)
                curr_layer = tok{1};
            end
            continue;
        end

        if strcmp(curr_layer, target_layer)
            if strcmp(ln, '_PLINE')
                if in_pline && ~isempty(pts)
                    polys{end+1} = pts; %#ok<AGROW>
                end
                in_pline = true;
                pts      = [];
                continue;
            end
            if in_pline
                if contains(ln, ',')
                    nums = sscanf(strrep(ln, ',', ' '), '%f');
                    if numel(nums) >= 2
                        pts(end+1, :) = [nums(1), nums(2)]; %#ok<AGROW>
                    end
                elseif strcmpi(ln, 'c') || startsWith(ln, '_') || startsWith(ln, '-')
                    if ~isempty(pts)
                        polys{end+1} = pts; %#ok<AGROW>
                        pts = [];
                    end
                    in_pline = false;
                end
            end
        end
    end
    if in_pline && ~isempty(pts)
        polys{end+1} = pts;
    end
end

%% ===== 主桁楕円穴の中心・径・傾きを抽出 =====
function info = fit_main_ellipse(poly, has_spar_axis, tilt_deg)
    pts = poly;
    if size(pts, 1) > 1 && norm(pts(1,:) - pts(end,:)) < 1e-6
        pts = pts(1:end-1, :);
    end
    C = mean(pts, 1).';
    d = pts - C.';

    if ~has_spar_axis
        cov_m = (d.' * d) / size(d, 1);
        [V, D] = eig(cov_m);
        [~, idx_max] = max(diag(D));
        u_maj = V(:, idx_max);
        if u_maj(2) < 0, u_maj = -u_maj; end
        tilt_deg = atan2d(-u_maj(1), u_maj(2));
    end

    ca = cosd(tilt_deg);
    sa = sind(tilt_deg);
    proj_x =  d(:,1) * ca + d(:,2) * sa;
    proj_z = -d(:,1) * sa + d(:,2) * ca;

    Dx_hole = max(proj_x) - min(proj_x);
    Dz_hole = max(proj_z) - min(proj_z);

    cx_loc    = 0.5 * (max(proj_x) + min(proj_x));
    cz_loc    = 0.5 * (max(proj_z) + min(proj_z));
    C_refined = C + [ca, -sa; sa, ca] * [cx_loc; cz_loc];

    info = struct();
    info.C        = C_refined;
    info.Dx_hole  = Dx_hole;
    info.Dz_hole  = Dz_hole;
    info.tilt_deg = tilt_deg;
    info.poly     = poly;
end

%% ===== リアスパー円穴の中心・径をロバスト抽出（片側逃げ形状に対応） =====
function info = fit_rear_circle_robust(poly)
    pts = poly;
    if size(pts, 1) > 1 && norm(pts(1,:) - pts(end,:)) < 1e-6
        pts = pts(1:end-1, :);
    end

    z_min  = min(pts(:,2));
    z_max  = max(pts(:,2));
    x_min  = min(pts(:,1));
    x_max  = max(pts(:,1));

    D_hole = z_max - z_min;
    R_hole = D_hole / 2;
    zc     = 0.5 * (z_min + z_max);

    xc_cands   = [x_max - R_hole, x_min + R_hole, 0.5 * (x_min + x_max)];
    best_score = -1;
    best_xc    = xc_cands(1);
    tol_r      = max(0.05, 0.005 * R_hole);

    for k = 1:numel(xc_cands)
        xc      = xc_cands(k);
        dists   = hypot(pts(:,1) - xc, pts(:,2) - zc);
        inliers = sum(abs(dists - R_hole) <= tol_r);
        if inliers > best_score
            best_score = inliers;
            best_xc    = xc;
        end
    end

    info = struct();
    info.C      = [best_xc; zc];
    info.D_hole = D_hole;
    info.poly   = poly;
end
