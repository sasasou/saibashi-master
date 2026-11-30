function af = load_airfoil_dat(filepath)
% LOAD_AIRFOIL_DAT 翼型データ(.dat / 2列テキスト)を読み込み上面・下面に分離する
%
%   af = load_airfoil_dat(filepath)
%
% 対応形式:
%   - Selig 形式（TE -> 上面 -> LE -> 下面 -> TE の1連続ブロック）
%   - Lednicer 形式（ヘッダ行 + 点数行 + 上面 LE->TE + 空行 + 下面 LE->TE）
%   - 汎用 2列テキスト / CSV（カンマ区切り・スペース区切り両対応）
%
% 出力構造体 af:
%   af.name : 翼型名（1行目のヘッダまたはファイル名）
%   af.x_u  : 上面の無次元弦位置 [0..1]（単調増加）
%   af.z_u  : 上面の無次元高さ z/c
%   af.x_l  : 下面の無次元弦位置 [0..1]（単調増加）
%   af.z_l  : 下面の無次元高さ z/c

    if ~exist(filepath, 'file')
        error('load_airfoil_dat:FileNotFound', ...
            '翼型ファイルが見つかりません: %s', filepath);
    end

    raw_text = fileread(filepath);
    lines = regexp(raw_text, '\r\n|\n|\r', 'split');

    % ファイル名をデフォルトの翼型名とする
    [~, default_name] = fileparts(filepath);
    af_name = default_name;

    % 空行で区切られた数値ブロックを抽出
    blocks = {};
    curr_block = [];
    header_captured = false;

    for i = 1:numel(lines)
        ln = strtrim(lines{i});
        if isempty(ln)
            if ~isempty(curr_block)
                blocks{end+1} = curr_block; %#ok<AGROW>
                curr_block = [];
            end
            continue;
        end
        if startsWith(ln, '#') || startsWith(ln, '%')
            continue;
        end

        % カンマ区切りにも対応するためカンマを空白に置換して数値パース
        nums = sscanf(strrep(ln, ',', ' '), '%f');
        if numel(nums) >= 2
            curr_block(end+1, :) = [nums(1), nums(2)]; %#ok<AGROW>
        elseif ~header_captured && isempty(blocks) && isempty(curr_block)
            af_name = ln;
            header_captured = true;
        end
    end
    if ~isempty(curr_block)
        blocks{end+1} = curr_block;
    end

    if isempty(blocks)
        error('load_airfoil_dat:NoData', ...
            '有効な座標データが読み込めませんでした: %s', filepath);
    end

    % --- Lednicer形式の点数行（先頭ブロックが1行のみで x > 2 かつ y > 2）を除去 ---
    if numel(blocks) >= 3 && size(blocks{1}, 1) == 1 && ...
            blocks{1}(1,1) > 2 && blocks{1}(1,2) > 2
        blocks(1) = [];
    end

    if numel(blocks) >= 2
        % Lednicer形式（2ブロック: 上面と下面が分離）
        b1 = blocks{1};
        b2 = blocks{2};
        % 点数行が第1ブロックの先頭にくっついている場合の除去
        if size(b1, 1) > 2 && b1(1,1) > 2 && b1(1,2) > 2
            b1(1, :) = [];
        end
        % 平均 z が大きい方を上面とする
        if mean(b1(:, 2)) >= mean(b2(:, 2))
            upper_raw = b1;
            lower_raw = b2;
        else
            upper_raw = b2;
            lower_raw = b1;
        end
    else
        % Selig形式（1ブロック: TE -> 上面 -> LE -> 下面 -> TE）
        pts = blocks{1};
        if size(pts, 1) > 3 && pts(1,1) > 2 && pts(1,2) > 2
            pts(1, :) = [];
        end
        [~, idx_le] = min(pts(:, 1));
        if idx_le <= 1 || idx_le >= size(pts, 1)
            error('load_airfoil_dat:InvalidSelig', ...
                'Selig形式の前縁(最小x)を特定できませんでした: %s', filepath);
        end
        seg1 = pts(1:idx_le, :);
        seg2 = pts(idx_le:end, :);
        if mean(seg1(:, 2)) >= mean(seg2(:, 2))
            upper_raw = seg1;
            lower_raw = seg2;
        else
            upper_raw = seg2;
            lower_raw = seg1;
        end
    end

    % --- 前縁 x=0、後縁 x=1 に正規化し単調増加列へ整形 ---
    x_min = min([upper_raw(:,1); lower_raw(:,1)]);
    x_max = max([upper_raw(:,1); lower_raw(:,1)]);
    chord_raw = x_max - x_min;
    if chord_raw <= 0
        error('load_airfoil_dat:ZeroChord', '翼型の弦長が0です: %s', filepath);
    end

    [x_u, z_u] = clean_surface(upper_raw, x_min, chord_raw);
    [x_l, z_l] = clean_surface(lower_raw, x_min, chord_raw);

    af = struct();
    af.name = af_name;
    af.x_u  = x_u;
    af.z_u  = z_u;
    af.x_l  = x_l;
    af.z_l  = z_l;
end

%% ===== 補助関数: 座標正規化・重複除去・単調昇順化 =====
function [x_out, z_out] = clean_surface(raw, x_min, chord_raw)
    x = (raw(:, 1) - x_min) / chord_raw;
    z = raw(:, 2) / chord_raw;
    [x_sorted, ord] = sort(x, 'ascend');
    z_sorted = z(ord);

    % 同一 x 座標がある場合は平均化（interp1 用の厳密単調増加保証）
    [x_uniq, ~, ic] = unique(round(x_sorted, 10), 'stable');
    z_uniq = accumarray(ic, z_sorted, [], @mean);

    x_out = x_uniq(:).';
    z_out = z_uniq(:).';
end
