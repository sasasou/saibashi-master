function sec = interpolate_scr_rib(scr, span_y)
% INTERPOLATE_SCR_RIB SCR読み込み済みリブ群から任意スパン位置の断面パラメータを線形補間する
%
%   sec = interpolate_scr_rib(scr, span_y)
%
% 入力:
%   scr    : load_ribs_scr の出力構造体
%   span_y : 対象スパン位置 [mm]（scr.span_min 〜 scr.span_max）
%
% 出力構造体 sec:
%   sec.span_y       : スパン位置 [mm]
%   sec.chord        : 線形補間後のコード長 [mm]
%   sec.ref_rib_text : 参照した前後リブの注記（例 'I1 (246) - I2 (492)'）
%   sec.main         : 線形補間後の主桁楕円 struct('C', [X;Z], 'Dx_hole', ..., 'Dz_hole', ..., 'tilt_deg', ...)
%   sec.rear         : 線形補間後のリアスパー円 struct('C', [X;Z], 'D_hole', ...)
%   sec.outline_X    : 線形補間後のリブ外形 X 座標 [mm]（前後リブの上下面を正規化弦位置で線形補間）
%   sec.outline_Z    : 線形補間後のリブ外形 Z 座標 [mm]

    ys = [scr.ribs.span_y];
    if span_y < scr.span_min - 1e-6 || span_y > scr.span_max + 1e-6
        error('interpolate_scr_rib:OutOfRange', ...
            '指定スパン位置 %.1f mm がSCRの範囲 [%.1f, %.1f] mm の外です。', ...
            span_y, scr.span_min, scr.span_max);
    end
    span_y = min(scr.span_max, max(scr.span_min, span_y));

    % 前後のリブインデックスを特定
    idx_hi = find(ys >= span_y, 1, 'first');
    if isempty(idx_hi), idx_hi = numel(ys); end
    if idx_hi == 1
        idx_lo = 1;
        t = 0.0;
    else
        idx_lo = idx_hi - 1;
        dy = ys(idx_hi) - ys(idx_lo);
        if dy <= 1e-9
            t = 0.0;
        else
            t = (span_y - ys(idx_lo)) / dy;
        end
    end

    r1 = scr.ribs(idx_lo);
    r2 = scr.ribs(idx_hi);

    % 線形補間
    sec = struct();
    sec.span_y = span_y;
    sec.chord  = (1 - t) * r1.chord + t * r2.chord;

    sec.main = struct();
    sec.main.C        = (1 - t) * r1.main.C        + t * r2.main.C;
    sec.main.Dx_hole  = (1 - t) * r1.main.Dx_hole  + t * r2.main.Dx_hole;
    sec.main.Dz_hole  = (1 - t) * r1.main.Dz_hole  + t * r2.main.Dz_hole;
    sec.main.tilt_deg = (1 - t) * r1.main.tilt_deg + t * r2.main.tilt_deg;

    sec.rear = struct();
    sec.rear.C      = (1 - t) * r1.rear.C      + t * r2.rear.C;
    sec.rear.D_hole = (1 - t) * r1.rear.D_hole + t * r2.rear.D_hole;

    % リブ外形ポリラインも前後2枚のリブから正規化弦位置 (x/c) で線形補間する
    if t <= 1e-9
        sec.outline_X = r1.outline_X;
        sec.outline_Z = r1.outline_Z;
        sec.is_outline_interpolated = false;
    elseif t >= 1.0 - 1e-9
        sec.outline_X = r2.outline_X;
        sec.outline_Z = r2.outline_Z;
        sec.is_outline_interpolated = false;
    else
        [sec.outline_X, sec.outline_Z] = interpolate_rib_outline(r1, r2, t);
        sec.is_outline_interpolated = true;
    end

    if idx_lo == idx_hi
        sec.ref_rib_text = sprintf('%s (%.0f mm)', r1.name, r1.span_y);
    else
        sec.ref_rib_text = sprintf('%s (%.0f) - %s (%.0f) 線形補間', r1.name, r1.span_y, r2.name, r2.span_y);
    end
end

%% ===== 前後2枚のリブ外形ポリラインを正規化弦位置で線形補間 =====
function [out_X, out_Z] = interpolate_rib_outline(r1, r2, t)
    [up1_x, up1_z, lo1_x, lo1_z, xle1, xte1] = split_rib_upper_lower(r1.outline_X, r1.outline_Z);
    [up2_x, up2_z, lo2_x, lo2_z, xle2, xte2] = split_rib_upper_lower(r2.outline_X, r2.outline_Z);

    % 前縁・後縁はコサイン分布で密に、桁間（中央域）は等間隔で密にサンプリング
    xi_cos = 0.5 * (1 - cos(linspace(0, pi, 181)));
    xi_mid = linspace(0.05, 0.95, 181);
    xi     = unique([0, xi_cos, xi_mid, 1]);

    z_up1 = sample_chain_at_xi(up1_x, up1_z, xle1, xte1, xi, 'upper');
    z_lo1 = sample_chain_at_xi(lo1_x, lo1_z, xle1, xte1, xi, 'lower');
    z_up2 = sample_chain_at_xi(up2_x, up2_z, xle2, xte2, xi, 'upper');
    z_lo2 = sample_chain_at_xi(lo2_x, lo2_z, xle2, xte2, xi, 'lower');

    x_le_i = (1 - t) * xle1 + t * xle2;
    x_te_i = (1 - t) * xte1 + t * xte2;
    x_i    = x_le_i + xi * (x_te_i - x_le_i);

    z_up_i = (1 - t) * z_up1 + t * z_up2;
    z_lo_i = (1 - t) * z_lo1 + t * z_lo2;

    % 上面 (LE -> TE) + 下面 (TE -> LE) の閉じたポリラインを構成
    out_X = [x_i, fliplr(x_i)];
    out_Z = [z_up_i, fliplr(z_lo_i)];
    if hypot(out_X(1) - out_X(end), out_Z(1) - out_Z(end)) > 1e-9
        out_X(end+1) = out_X(1);
        out_Z(end+1) = out_Z(1);
    end
end

function [up_x, up_z, lo_x, lo_z, x_le, x_te] = split_rib_upper_lower(px_in, pz_in)
    px = px_in(:);
    pz = pz_in(:);
    if numel(px) >= 2 && hypot(px(1) - px(end), pz(1) - pz(end)) < 1e-6
        px = px(1:end-1);
        pz = pz(1:end-1);
    end
    n = numel(px);
    [x_le, i_le] = min(px);
    [x_te, i_te] = max(px);

    if i_le < i_te
        idx1 = i_le:i_te;
        idx2 = [i_le:-1:1, n:-1:i_te];
    else
        idx1 = [i_le:n, 1:i_te];
        idx2 = i_le:-1:i_te;
    end

    if mean(pz(idx1)) >= mean(pz(idx2))
        up_x = px(idx1); up_z = pz(idx1);
        lo_x = px(idx2); lo_z = pz(idx2);
    else
        up_x = px(idx2); up_z = pz(idx2);
        lo_x = px(idx1); lo_z = pz(idx1);
    end
end

function zq = sample_chain_at_xi(cx, cz, x_le, x_te, xi, mode)
    n_q  = numel(xi);
    zq   = nan(1, n_q);
    xq   = x_le + xi * (x_te - x_le);

    x1 = cx(1:end-1); x2 = cx(2:end);
    z1 = cz(1:end-1); z2 = cz(2:end);
    xmin_e = min(x1, x2);
    xmax_e = max(x1, x2);
    dx_e   = x2 - x1;

    zq(1)   = cz(1);
    zq(end) = cz(end);

    for k = 2:(n_q - 1)
        x   = xq(k);
        hit = (x >= xmin_e - 1e-9) & (x <= xmax_e + 1e-9) & (abs(dx_e) > 1e-10);
        if ~any(hit)
            continue;
        end
        th = (x - x1(hit)) ./ dx_e(hit);
        th = min(1.0, max(0.0, th));
        zh = z1(hit) + th .* (z2(hit) - z1(hit));
        if strcmp(mode, 'upper')
            % ストリンガー溝等がある場合は内側（安全側）を採用
            zq(k) = min(zh);
        else
            zq(k) = max(zh);
        end
    end

    valid = ~isnan(zq);
    if ~all(valid) && nnz(valid) >= 2
        zq(~valid) = interp1(xi(valid), zq(valid), xi(~valid), 'linear', 'extrap');
    end
end
