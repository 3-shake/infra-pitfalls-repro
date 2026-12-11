# Running on Floci

[README](../README.md) の「How It Works」と「Limitations」の詳しい内容です。Floci 2.6.0 で確かめました。

## What `make up` Does

- Floci のコンテナを起動します
  - イメージのバージョンは `scripts/floci.sh` で固定しています
- アクセスキーを作ります
  - 公開されている `test` のキーは kubectl の認証で拒否されるので、Floci の IAM にユーザーを作り、そのアクセスキーを `.floci/credentials` に書きます
  - `test` のキーも、Floci が発行するこのキーもダミーで、実物の AWS では使えません。`.floci/` はコミットしません
- state を置く S3 バケットを作ります
- EKS のクラスターを作ります
  - クラスター `pitfalls`（1.36）を AWS CLI で作り、その kubeconfig を `.kube/config` に書きます

## Connection Settings

- AWS CLI と Terraform
  - 向け先は `mise.toml` で Floci に固定しています
  - provider には `allowed_account_ids = ["000000000000"]` を書いてあり、Floci のアカウント以外には適用されません
- kubectl と Helm
  - `mise.toml` の `KUBECONFIG` でリポジトリの中の `.kube/config` を読みます。スクリプトはコンテキスト `pitfalls` でしか動きません

## Differences from Real AWS

- IAM
  - ポリシーは既定では評価されず、AWS の API への要求はどのキーで署名しても通ります（[IAM Enforcement Mode](https://github.com/floci-io/floci/blob/2.6.0/docs/services/iam.md?plain=1#L2548-L2550)）
  - ロールの信頼ポリシーも確かめません。EventBridge Scheduler のスケジュールと Pod Identity の関連付けは、信頼ポリシーがそのサービスに合わないロールでも作れました
- アカウントと状態
  - `make up` で作るキーのアカウントは `000000000000` になります
  - 状態はメモリにしかなく、Floci を止めると消えます（[Storage](https://github.com/floci-io/floci/blob/2.6.0/docs/configuration/storage.md?plain=1#L40-L45)）

## EKS Cluster

- 中身は k3s です
  - Kubernetes の API サーバー、スケジューラー、コントローラーは k3s のものが動きます
- アドオン
  - EKS のアドオンは記録だけで、クラスターに Pod を作りません（[Metadata recording only](https://github.com/floci-io/floci/blob/2.6.0/docs/services/eks.md?plain=1#L216-L218)）。EBS CSI driver も入っていないので、03 は Helm の chart で入れます
- StorageClass
  - Floci は k3s の `local-path` を外すので、クラスターに StorageClass はありません（[Storage classes](https://github.com/floci-io/floci/blob/2.6.0/docs/services/eks.md?plain=1#L954-L958)）
- EBS のボリューム
  - Floci はボリュームの中身を疎なファイルで持ち、ノードのコンテナに loop デバイスとして付けます（[Volumes](https://github.com/floci-io/floci/blob/2.6.0/docs/services/ec2.md?plain=1#L1401-L1403)）
- ディスクの空き
  - Docker のディスクの空きが 10% を切ると、k3s のノードに `disk-pressure` の taint が付きます
  - Floci が kubelet に `nodefs.available<10%` を渡していて、変えられません（[`EksNodeCapacity.java`](https://github.com/floci-io/floci/blob/2.6.0/src/main/java/io/floci/aws/services/eks/EksNodeCapacity.java#L24-L25)）

## Listening Ports

- `127.0.0.1` でだけ待ち受けるもの
  - Floci の API（4566）と ECR のレジストリ（5100）
- すべてのアドレスで待ち受けるもの
  - k3s の API サーバー（6500 から）。Floci 2.6.0 が公開先のアドレスを指定しないため、Mac のすべてのアドレスで待ち受けます。認証の無い要求は `401` で拒否されました

## Container and Volume Names

- Floci が起動するコンテナとボリュームの名前（`floci-aws-ecr-registry`、`floci-aws-ec2-volumes` など）は固定です
  - `make down` はそれを名前で消すので、ほかの Floci と同時に動かさないでください

## Telemetry

- 送らないとされています
  - Floci の公式ドキュメントに `no telemetry` とあります（[Why Floci?](https://github.com/floci-io/floci/blob/2.6.0/docs/index.md?plain=1#L19)）
