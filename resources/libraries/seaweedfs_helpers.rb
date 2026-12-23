require 'openssl'
require 'yaml'

module Seaweedfs
  module Helpers
    def generate_random_key(len)
      chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'
      key = ''
      len.times { key << chars[rand(chars.size)] }
      key
    end

    def get_cdomain
      if File.exist?('/etc/redborder/cdomain')
        File.read('/etc/redborder/cdomain').strip
      else
        'redborder.cluster'
      end
    end

    # The S3 service of the cluster is already configured (by the first S3 manager)
    def s3_ready?
      `serf members list`.split("\n").any? { |member| member.include?('s3=ready') }
    end

    # Address of this node in the sync network (serf.sync_net of rb_init_conf.yml), as
    # cookbook-rb-manager does. Used by chef-solo, before ipaddress_sync is known
    def local_sync_ip
      init_conf = YAML.safe_load(File.read('/etc/redborder/rb_init_conf.yml'))
      sync_net = init_conf.is_a?(Hash) ? init_conf.dig('serf', 'sync_net').to_s.sub(%r{/.*}, '') : ''
      return node['ipaddress'] if sync_net.empty?

      route = `ip route get #{sync_net} 2>/dev/null`.lines.first.to_s.split
      src = route.index('src')
      src && route[src + 1] ? route[src + 1] : node['ipaddress']
    rescue StandardError
      node['ipaddress']
    end

    # [[name, ip], ...] of the S3 managers, in the order of managers_with_s3. This node is
    # always included (it is the only one while it is configured by chef-solo). Nodes are
    # compared by address: in chef-solo node.name is the FQDN, not the manager name
    def s3_cluster_nodes(managers_with_s3, cluster_info, ipaddress)
      nodes = managers_with_s3.map do |name|
        ip = cluster_info.dig(name, 'ipaddress_sync')
        ip = ipaddress if (ip.nil? || ip.empty?) && name == node.name
        [name, ip]
      end
      nodes.reject! { |_name, ip| ip.nil? || ip.empty? }
      nodes.uniq! { |_name, ip| ip }
      nodes << [node.name, ipaddress] unless nodes.any? { |_name, ip| ip == ipaddress }
      nodes
    end

    # Raft needs an odd number of masters: 1 with 1 or 2 S3 managers, 3 (max_masters) with more
    def seaweedfs_masters(s3_nodes)
      count = s3_nodes.size >= 3 ? node['seaweedfs']['max_masters'] : 1
      s3_nodes.first(count).map { |_name, ip| ip }
    end

    # 000: one copy. 001: one more copy in another volume server (manager) of the same rack
    def seaweedfs_replication(s3_nodes)
      s3_nodes.size > 1 ? '001' : '000'
    end

    # Masters and replication of the cluster (#27592). Once set they are kept in the node
    # (seaweedfs/topology) and only grow on their own:
    #   - masters: they change only to a list that contains every current master (1 -> 3)
    #   - replication: 000 -> 001
    # Anything else (fewer S3 managers, other managers, an incomplete topology) keeps them, with a
    # warning: a search or a data bag that returns fewer managers must not leave a master alone
    # with its own data (replication 000), it would delete the volumes of the others when they
    # meet again. The only shrinks done on their own are the ones explained by retired managers
    # (rb_cluster_members.sh retire), whose sync addresses come in retired_ips:
    #   - a single master that was retired moves to the S3 managers left (its state, the volume
    #     ids and file keys, is rebuilt from the heartbeats of the volume servers). With 3 masters
    #     the raft peers are never changed on their own (cluster.raft.remove by hand)
    #   - replication 001 -> 000 when one S3 manager is left and every other one was retired
    # Any other shrink is an operator action (delete seaweedfs/topology in the node).
    # 'nodes' are the S3 managers known: they only grow, and lose only retired ones. The first
    # time, the current masters and replication are read from /etc/default/seaweedfs-filer (upgrade)
    # Returns [masters, replication, nodes]
    def seaweedfs_topology(s3_nodes, topology_degraded, retired_ips = [])
      wanted_masters = seaweedfs_masters(s3_nodes)
      wanted_replication = seaweedfs_replication(s3_nodes)
      s3_ips = s3_nodes.map { |_name, ip| ip }
      retired_ips = Array(retired_ips) - s3_ips
      current = node['seaweedfs']['topology'] ? node['seaweedfs']['topology'].to_hash : current_seaweedfs_topology
      current_masters = current['masters'].to_a
      current_replication = current['replication']
      known = current['nodes'].to_a

      return [wanted_masters, wanted_replication, s3_ips] if current_masters.empty? || current_replication.nil?

      if topology_degraded
        Chef::Log.warn('SeaweedFS: incomplete cluster topology, masters and replication are kept')
        return [current_masters, current_replication, known.empty? ? s3_ips : known]
      end

      # S3 managers known before and missing now: all of them retired, or not explained
      gone = known - s3_ips
      gone_retired = !gone.empty? && (gone - retired_ips).empty?

      masters = current_masters
      if wanted_masters != current_masters
        if (current_masters - wanted_masters).empty?
          masters = wanted_masters
          Chef::Log.info("SeaweedFS masters: #{current_masters.join(',')} -> #{wanted_masters.join(',')}")
        elsif current_masters.size == 1 && retired_ips.include?(current_masters.first)
          masters = wanted_masters
          Chef::Log.warn("SeaweedFS master #{current_masters.first} was retired: masters #{wanted_masters.join(',')}")
        elsif current_masters.size > 1 && !(current_masters & retired_ips).empty?
          Chef::Log.warn("SeaweedFS masters kept (#{current_masters.join(',')}): #{(current_masters & retired_ips).join(',')} was retired. " \
                         'Raft peers are not changed on their own: remove it with cluster.raft.remove in weed shell')
        else
          Chef::Log.warn("SeaweedFS masters kept (#{current_masters.join(',')}): the S3 managers would give #{wanted_masters.join(',')}")
        end
      end

      replication = current_replication
      if wanted_replication != current_replication
        if current_replication == '000'
          replication = wanted_replication
        elsif wanted_replication == '000' && gone_retired
          replication = wanted_replication
          Chef::Log.warn("SeaweedFS replication #{current_replication} -> 000: the other S3 managers were retired (#{gone.join(',')})")
        else
          Chef::Log.warn("SeaweedFS replication kept (#{current_replication}): the S3 managers would give #{wanted_replication}")
        end
      end

      [masters, replication, (known - retired_ips) | s3_ips]
    end

    # Masters and replication of the running configuration of this node, {} if it has none
    def current_seaweedfs_topology
      options = File.read('/etc/default/seaweedfs-filer')
      masters = options[/-master=(\S+)/, 1].to_s.split(',').map { |peer| peer.sub(/:\d+\z/, '') }
      replication = options[/-defaultReplicaPlacement=(\d{3})/, 1]
      masters.empty? || replication.nil? ? {} : { 'masters' => masters, 'replication' => replication }
    rescue StandardError
      {}
    end

    # JWT key of the security.toml, the same in every node: derived from the S3 secret of the
    # cluster, a different one for each use
    def seaweedfs_key(secret, use)
      OpenSSL::HMAC.hexdigest('SHA256', secret, "seaweedfs-jwt-#{use}")
    end

    def master_peers(masters)
      masters.map { |ip| "#{ip}:#{node['seaweedfs']['master_port']}" }.join(',')
    end

    def weed_shell(masters, commands)
      script = "lock\n#{commands.join("\n")}\nunlock\n"
      IO.popen(['/usr/bin/weed', 'shell', "-master=#{master_peers(masters)}"], 'r+', err: [:child, :out]) do |io|
        io.write(script)
        io.close_write
        output = io.read
        Chef::Log.info("weed shell: #{output}")
      end
      $?.success?
    end

    def service_active?(service)
      system("systemctl is-active #{service} --quiet")
    end
  end
end
